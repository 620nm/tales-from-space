local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")

-- Item 4 proof across BOTH bodies (APLU MK-I Ripley and android shell):
-- Every incapacitation cause stops remote control on the same tick, cancels
-- held/queued movement and active `do_after`s started on the driven body,
-- and lets a recovered pilot still seated / at the laptop resume cleanly on
-- a fresh generation with zero old input replay and stale generations dropped.
--
-- Causes tested on BOTH Ripley MK-I AND android shell:
--   1. unconscious (oxy = 60 -> consciousness = 0, health = 40 > crit)
--   2. crit (brute = 100 -> health = 0)
--   3. stunned — both `knockdown` (primary controllable == true) and `stun`
--      (incapacitates == true, primary controllable == false)
--   4. dead (brute = 105 -> health = -5, dead + undone)
--   5. brain removed (`t.remove_organ(player, "brain")`)
--   6. ejected / forced removal (Ripley eject; android close_app)
--   7. disconnected (`t.disconnect`, then reconnect via `t.connect(profile)`)

local PROFILE_MECH = string.format("%064x", 9801)
local PROFILE_SHELL = string.format("%064x", 9802)
local PROFILE_HELPER = string.format("%064x", 9803)
local PROFILE_SHELL_BRAIN = string.format("%064x", 9804)
local SHELL_ID_FIELD = "lunatic/tfs:android_shell_id"
local COUNTDOWN = 120

t.world(
    [==[(
    name: "pilot incapacitation",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "##############",
                "#............#",
                "#............#",
                "#............#",
                "#............#",
                "#............#",
                "##############",
            ],
            structures: [
                (2, 2, "player_spawn", { "jobs": "assistant" }),
                (2, 3, "player_spawn", { "jobs": "engineer" }),
                (8, 2, "player_spawn", { "jobs": "medic" }),
                (8, 4, "player_spawn", { "jobs": "captain" }),
                (4, 2, "crate"),
                (11, 2, "airlock"),
            ],
            mobs: [
                (3, 2, "ripley_mki"),
                (10, 2, "android_shell"),
            ],
            items: [
                (8, 3, "laptop"),
                (8, 4, "laptop"),
                (9, 2, "crowbar"),
            ],
        ),
    ],
    roof: [
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
    ],
)]==],
    0,
    "space_station"
)

local p_mech = t.connect(PROFILE_MECH)
assert(t.prepare(p_mech, { name = "Mech Pilot", choices = { ranked = { "assistant" }, fallback = false } }))
assert(t.ready(p_mech))

local p_shell = t.connect(PROFILE_SHELL)
assert(t.prepare(p_shell, { name = "Shell Operator", choices = { ranked = { "medic" }, fallback = false } }))
assert(t.ready(p_shell))

local helper = t.connect(PROFILE_HELPER)
assert(t.prepare(helper, { name = "Mech Helper", choices = { ranked = { "engineer" }, fallback = false } }))
assert(t.ready(helper))

local p_brain = t.connect(PROFILE_SHELL_BRAIN)
assert(t.prepare(p_brain, { name = "Shell Backup", choices = { ranked = { "captain" }, fallback = false } }))
assert(t.ready(p_brain))

t.preparation_steps(COUNTDOWN * t.tick_hz())
assert(t.round_status().phase == "playing", "all test operators admitted")
t.run_seconds(0.5)

local function scope_of(player: number, channel: string?): ui_controls.Scope
    return assert(t.ui_document(player, channel), "document scope open")
end

local function control(player: number, suffix: string, channel: string?): string
    local address = scope_of(player, channel)
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

local function desktop_data(player: number): ui_controls.Record
    local state = ui_controls.record(assert(t.ui(player), "laptop desktop open"))
    local script = if state.script then ui_controls.record(state.script) else state
    return ui_controls.record(script.data)
end

local function find_android_uid(player: number): number
    local raw = desktop_data(player).apps
    assert(type(raw) == "table", "laptop apps present")
    for _, row in ui_controls.rows(raw) do
        if row.app_id == "android" then
            return ui_controls.number(row.uid)
        end
    end
    error("android app not installed on laptop")
end

local function start_ripley_wait(player: number): ()
    -- Let the hydraulic clamp's 1.5 s cooldown expire between consecutive cases.
    t.run_seconds(1.6)
    local crate = assert(t.remote_target_at(player, 4, 2, "crate"), "crate in reach of ripley")
    t.remote_click(player, 4, 2, crate)
    t.run_ticks(2)
    local r = assert(t.remote(player), "ripley remote active")
    assert(r.progress_jobs > 0, "ripley do_after started")
end

local function start_shell_wait(player: number): ()
    local airlock = assert(t.remote_target_at(player, 11, 2, "airlock"), "airlock in reach of shell")
    t.remote_click(player, 11, 2, airlock)
    t.run_ticks(2)
    local r = assert(t.remote(player), "shell remote active")
    assert(r.progress_jobs > 0, "shell pry do_after started")
end

local function assert_same_tick_stop(
    player: number,
    old_gen: number,
    target_x: number,
    target_y: number,
    interrupted_before: number,
    label: string,
    trigger: () -> ()
): ()
    t.remote_move(player, "west")
    trigger()
    assert(t.remote(player) == nil, label .. ": remote control stopped same tick")
    assert(
        #t.ledger_rows("do_after_interrupted") > interrupted_before,
        label .. ": active do_after canceled same tick"
    )
    t.run_ticks(3)
    assert(#t.bodies_at(target_x, target_y) > 0, label .. ": driven body stayed at original tile")
    t.remote_move(player, "south", old_gen)
    t.run_ticks(3)
    assert(#t.bodies_at(target_x, target_y) > 0, label .. ": stale generation move ignored")
end

local function resume_ripley(player: number, prev_gen: number): number
    t.ui_press(player, control(player, "/resume", "cockpit"))
    t.run_ticks(3)
    local r = assert(t.remote(player), "ripley resumed")
    assert(r.generation > prev_gen, "ripley resumed on fresh generation")
    return r.generation
end

local function launch_shell(player: number, app_uid: number, prev_gen: number): number
    t.ui_press(player, control(player, "/app/" .. tostring(app_uid) .. "/launch"))
    t.run_ticks(3)
    local r = assert(t.remote(player), "android shell resumed")
    assert(r.generation > prev_gen, "android shell resumed on fresh generation")
    return r.generation
end

-- === Part A: Ripley MK-I ===
local ripley_target = assert(t.target_at(p_mech, 3, 2, 'name:APLU MK-I "Ripley"'), "ripley visible")
t.click(p_mech, 3, 2, ripley_target)
t.run_seconds(1.2)
local r_gen = assert(t.remote(p_mech), "p_mech piloting ripley").generation

-- A1. Unconscious (oxy = 60 -> consciousness = 0, health = 40 > crit).
start_ripley_wait(p_mech)
assert_same_tick_stop(p_mech, r_gen, 3, 2, #t.ledger_rows("do_after_interrupted"), "mech unconscious", function()
    t.set_health(p_mech, { oxy = 60 })
end)
t.set_health(p_mech, { oxy = 0 })
t.run_seconds(1.0)
r_gen = resume_ripley(p_mech, r_gen)

-- A2. Crit (health = 0).
start_ripley_wait(p_mech)
assert_same_tick_stop(p_mech, r_gen, 3, 2, #t.ledger_rows("do_after_interrupted"), "mech crit", function()
    t.set_health(p_mech, { brute = 100 })
end)
t.set_health(p_mech, { brute = 0 })
t.run_seconds(1.0)
r_gen = resume_ripley(p_mech, r_gen)

-- A3a. Knockdown (stops_remote = true while primary body stays controllable == true).
start_ripley_wait(p_mech)
assert_same_tick_stop(p_mech, r_gen, 3, 2, #t.ledger_rows("do_after_interrupted"), "mech knockdown", function()
    t.hold_posture(p_mech, "knockdown", 0.3)
    assert(assert(t.body(p_mech)).controllable, "knockdown keeps primary controllable == true")
end)
t.run_seconds(1.0)
r_gen = resume_ripley(p_mech, r_gen)

-- A3b. Stun (incapacitates = true, clears primary controllable == false).
start_ripley_wait(p_mech)
assert_same_tick_stop(p_mech, r_gen, 3, 2, #t.ledger_rows("do_after_interrupted"), "mech stun", function()
    t.hold_posture(p_mech, "stun", 0.3)
    assert(not assert(t.body(p_mech)).controllable, "stun clears primary controllable")
end)
t.run_seconds(1.0)
r_gen = resume_ripley(p_mech, r_gen)

-- A4. Disconnect + reconnect.
start_ripley_wait(p_mech)
local disc_before = #t.ledger_rows("do_after_interrupted")
t.remote_move(p_mech, "west")
t.disconnect(p_mech)
assert(#t.ledger_rows("do_after_interrupted") > disc_before, "mech disconnect cancels do_after same tick")
t.run_ticks(4)
assert(#t.bodies_at(3, 2) > 0, "mech did not replay held move during disconnect")
p_mech = t.connect(PROFILE_MECH)
t.run_ticks(4)
assert(t.ui(p_mech, "cockpit") ~= nil, "reconnect reopens cockpit suspended")
-- A reconnected socket gets a fresh SessionId whose generation counter restarts at 1.
r_gen = resume_ripley(p_mech, 0)

-- A5. Eject.
start_ripley_wait(p_mech)
assert_same_tick_stop(p_mech, r_gen, 3, 2, #t.ledger_rows("do_after_interrupted"), "mech eject", function()
    t.ui_press(p_mech, control(p_mech, "/eject", "cockpit"))
end)

-- Re-enter for dead test.
local ripley_reenter = assert(t.target_at(p_mech, 3, 2, 'name:APLU MK-I "Ripley"'), "ripley visible again")
t.click(p_mech, 3, 2, ripley_reenter)
t.run_seconds(1.2)
r_gen = assert(t.remote(p_mech), "re-entered ripley").generation

-- A6. Dead (brute = 105 -> health = -5).
start_ripley_wait(p_mech)
assert_same_tick_stop(p_mech, r_gen, 3, 2, #t.ledger_rows("do_after_interrupted"), "mech dead", function()
    t.set_health(p_mech, { brute = 105 })
end)

-- Helper pries dead pilot out and boards for brain removal test.
t.give(helper, "crowbar")
t.run_ticks(2)
local ripley_pry = assert(t.target_at(helper, 3, 2, 'name:APLU MK-I "Ripley"'))
t.click(helper, 3, 2, ripley_pry)
t.run_seconds(2.3)
t.drop(helper)
t.run_ticks(2)
local ripley_helper = assert(t.target_at(helper, 3, 2, 'name:APLU MK-I "Ripley"'))
t.click(helper, 3, 2, ripley_helper)
t.run_seconds(1.2)
local h_gen = assert(t.remote(helper), "helper piloting ripley").generation

-- A7. Brain removed (`t.remove_organ(helper, "brain")`).
start_ripley_wait(helper)
assert_same_tick_stop(helper, h_gen, 3, 2, #t.ledger_rows("do_after_interrupted"), "mech brain removed", function()
    t.remove_organ(helper, "brain")
end)

-- === Part B: Android shell (via laptop android.app) ===
laptop.ready(p_shell, 8, 3)
t.move(p_shell, "east")
t.run_seconds(0.4)
local shell_target = assert(t.target_at(p_shell, 10, 2, "name:android shell"), "android shell visible")
t.click(p_shell, 10, 2, shell_target)
t.run_ticks(2)
assert(type(t.field(shell_target, SHELL_ID_FIELD)) == "string", "shell ID assigned")
t.use_self(p_shell)
t.run_ticks(2)
local app_uid = find_android_uid(p_shell)
local s_gen = launch_shell(p_shell, app_uid, 0)

-- Have the shell pick up the crowbar at (9, 2) so it can pry the unpowered airlock at (11, 2).
local cb_id = assert(t.remote_target_at(p_shell, 9, 2, "crowbar"), "crowbar visible to shell")
t.remote_click(p_shell, 9, 2, cb_id)
t.run_ticks(2)

-- B1. Unconscious.
start_shell_wait(p_shell)
assert_same_tick_stop(p_shell, s_gen, 10, 2, #t.ledger_rows("do_after_interrupted"), "shell unconscious", function()
    t.set_health(p_shell, { oxy = 60 })
end)
t.set_health(p_shell, { oxy = 0 })
t.run_seconds(1.5)
s_gen = launch_shell(p_shell, app_uid, s_gen)

-- B2. Crit.
start_shell_wait(p_shell)
assert_same_tick_stop(p_shell, s_gen, 10, 2, #t.ledger_rows("do_after_interrupted"), "shell crit", function()
    t.set_health(p_shell, { brute = 100 })
end)
t.set_health(p_shell, { brute = 0 })
t.run_seconds(1.5)
s_gen = launch_shell(p_shell, app_uid, s_gen)

-- B3a. Knockdown (primary controllable == true).
start_shell_wait(p_shell)
assert_same_tick_stop(p_shell, s_gen, 10, 2, #t.ledger_rows("do_after_interrupted"), "shell knockdown", function()
    t.hold_posture(p_shell, "knockdown", 0.3)
    assert(assert(t.body(p_shell)).controllable, "shell operator knockdown keeps controllable == true")
end)
t.run_seconds(1.5)
s_gen = launch_shell(p_shell, app_uid, s_gen)

-- B3b. Stun (incapacitates == true).
start_shell_wait(p_shell)
assert_same_tick_stop(p_shell, s_gen, 10, 2, #t.ledger_rows("do_after_interrupted"), "shell stun", function()
    t.hold_posture(p_shell, "stun", 0.3)
    assert(not assert(t.body(p_shell)).controllable, "shell operator stun clears controllable")
end)
t.run_seconds(1.5)
s_gen = launch_shell(p_shell, app_uid, s_gen)

-- B4. Disconnect + reconnect.
start_shell_wait(p_shell)
local shell_disc_before = #t.ledger_rows("do_after_interrupted")
t.remote_move(p_shell, "west")
t.disconnect(p_shell)
assert(#t.ledger_rows("do_after_interrupted") > shell_disc_before, "shell disconnect cancels do_after same tick")
t.run_ticks(4)
assert(#t.bodies_at(10, 2) > 0, "shell did not replay held move during disconnect")
p_shell = t.connect(PROFILE_SHELL)
t.run_ticks(4)
-- Pick the laptop back up if an earlier crit/knockdown dropped it on (9, 2).
if t.hands(p_shell).held ~= "laptop" then
    laptop.take(p_shell, 9, 2)
end
t.use_self(p_shell)
t.run_ticks(2)
-- A reconnected socket gets a fresh SessionId whose generation counter restarts at 1.
s_gen = launch_shell(p_shell, app_uid, 0)

-- B5. Forced removal / custody lost (`close_app`).
start_shell_wait(p_shell)
assert_same_tick_stop(p_shell, s_gen, 10, 2, #t.ledger_rows("do_after_interrupted"), "shell close_app", function()
    t.ui_press(p_shell, control(p_shell, "/close_app"))
end)
s_gen = launch_shell(p_shell, app_uid, s_gen)

-- B6. Dead (p_shell drops laptop at (8, 2)).
start_shell_wait(p_shell)
assert_same_tick_stop(p_shell, s_gen, 10, 2, #t.ledger_rows("do_after_interrupted"), "shell dead", function()
    t.set_health(p_shell, { brute = 105 })
end)

-- B7. Brain removed (p_brain uses its own laptop at (8, 4) paired from (9, 3)).
laptop.ready(p_brain, 8, 4)
t.move(p_brain, "east")
t.run_seconds(0.4)
t.move(p_brain, "north")
t.run_seconds(0.4)
local b_shell_target = assert(t.target_at(p_brain, 10, 2, "name:android shell"), "android shell visible to backup")
t.click(p_brain, 10, 2, b_shell_target)
t.run_ticks(2)
t.use_self(p_brain)
t.run_ticks(2)
local b_uid = find_android_uid(p_brain)
local b_gen = launch_shell(p_brain, b_uid, 0)
start_shell_wait(p_brain)
assert_same_tick_stop(p_brain, b_gen, 10, 2, #t.ledger_rows("do_after_interrupted"), "shell brain removed", function()
    t.remove_organ(p_brain, "brain")
end)

assert(#t.script_errors() == 0, "no script errors in pilot_incapacitation_test")
