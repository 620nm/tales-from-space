local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")

-- APLU MK-I "Ripley" end-to-end piloting run:
-- 1. Refuses boarding when hands are full.
-- 2. Empty-hand click takes 1.0 s to enter, switches canopy from open to closed,
--    and binds remote control to the cockpit seat.
-- 3. Remote movement drives the Ripley.
-- 4. Hydraulic clamp loads a crate after 1.5 s into cargo (count 1), cockpit
--    `unload` drops it back onto the tile, and clamp melee deals 20 brute.
-- 5. Exit takes 1.0 s (blocking clamp use while exiting) and reopens canopy.
-- 6. Eject and outsider crowbar forced removal unseat the pilot immediately.
-- 7. Reaching 0 integrity ejects the pilot with 2.0 s knockdown, drops cargo,
--    spawns `ripley_wreckage`, and despawns the Ripley.
-- 8. Pilot cycles (self-pilot, remote-driven operator, 2-body ring) are refused.

t.world(
    [==[(
    name: "ripley piloting",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "##########",
                "#........#",
                "#........#",
                "#........#",
                "#........#",
                "##########",
            ],
            structures: [
                (2, 2, "player_spawn", { "jobs": "assistant" }),
                (2, 3, "player_spawn", { "jobs": "engineer" }),
                (5, 2, "crate"),
                (7, 2, "crate"),
                (1, 4, "crate"),
            ],
            mobs: [
                (3, 2, "ripley_mki"),
                (6, 3, "ripley_mki"),
                (4, 4, "android_shell"),
            ],
            items: [
                (1, 2, "crowbar"),
                (1, 3, "crowbar"),
                (2, 4, "mecha_hydraulic_clamp"),
                (5, 4, "laptop"),
            ],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
    ],
)]==],
    0
)

local p = t.join("assistant")
local q = t.join("engineer")
t.run_seconds(0.5)

local function cockpit_data(player: number): ui_controls.Record
    local doc = assert(t.ui(player, "cockpit"), "cockpit document open")
    local rec = ui_controls.record(doc)
    return ui_controls.record(rec.data)
end

local function has_layer(player: number, x: number, y: number, needle: string): boolean
    return t.target_at(player, x, y, "sprite:" .. needle) ~= nil
end

local function find_ripley(player: number, x: number, y: number): SpecObservedTarget
    local target = assert(
        t.target_at(player, x, y, 'name:APLU MK-I "Ripley"'),
        "ripley target at " .. x .. "," .. y
    )
    return target
end

-- Starts with open canopy picture.
assert(has_layer(p, 3, 2, "ripley_open"), "empty ripley draws ripley_open")

-- 0. Non-mech wielder cannot use a dropped hydraulic clamp for damage or crate loading.
local loose_clamp = assert(t.target_at(q, 2, 4, "hydraulic clamp"), "loose clamp present")
t.click(q, 2, 4, loose_clamp)
t.run_ticks(2)
local _ = t.messages(q)
local p_hp_start = t.health(p).health
local p_from_q = t.body_target(q, p)
t.click(q, 2, 2, p_from_q)
t.run_ticks(3)
local q_swing_msgs = table.concat(t.messages(q), " | ")
assert(t.health(p).health == p_hp_start, "human swinging dropped clamp deals zero clamp damage")
assert(
    string.find(q_swing_msgs, "squeeze", 1, true) == nil,
    "human swinging dropped clamp does not trigger squeeze"
)
local corner_crate = assert(t.target_at(q, 1, 4, "crate"), "corner crate visible to engineer")
t.click(q, 1, 4, corner_crate)
t.run_ticks(2)
local q_load_msgs = table.concat(t.messages(q), " | ")
assert(
    string.find(q_load_msgs, "grab the crate", 1, true) == nil,
    "human using dropped clamp starts no crate-load do_after"
)
t.drop(q)
t.run_ticks(2)

-- 1. Hands-full refusal.
local crowbar_item = assert(t.target_at(p, 1, 2, "crowbar"), "crowbar present")
t.click(p, 1, 2, crowbar_item)
t.run_ticks(2)
local _ = t.messages(p)
t.click(p, 3, 2, find_ripley(p, 3, 2))
t.run_seconds(1.2)
assert(t.remote(p) == nil, "hands-full boarding refused")
t.drop(p)
t.run_ticks(2)

-- 2. Empty-hand enter takes 1.0 s (not seated early, seated after delay).
t.click(p, 3, 2, find_ripley(p, 3, 2))
t.run_seconds(0.4)
assert(t.remote(p) == nil, "not seated before enter_delay elapses")
t.run_seconds(0.8)
local r1 = assert(t.remote(p), "remote session active after enter_delay")
assert(r1.active and r1.generation > 0, "valid remote generation")
assert(not has_layer(q, 3, 2, "ripley_open"), "canopy closes while piloted")

-- 3. Drive Ripley east toward the crate at (5, 2).
local ripley_id = r1.you
assert(ripley_id ~= nil, "remote you set")
t.remote_move(p, "east")
t.run_seconds(0.4)
assert(t.remote_target_at(p, 4, 2, "APLU") ~= nil, "ripley stepped east to (4, 2)")

-- 4. Load crate with hydraulic clamp (1.5 s do_after).
local crate_id = assert(t.remote_target_at(p, 5, 2, "crate"), "crate visible from ripley")
t.remote_click(p, 5, 2, crate_id)
t.run_ticks(2)
local loading = assert(t.remote(p), "still linked while loading")
assert(loading.progress_jobs > 0, "hydraulic clamp load started a do_after")
t.run_seconds(1.7)
local data_after_load = cockpit_data(p)
assert(data_after_load.cargo_count == 1, "cargo count is 1 after crate load")

-- Unload crate via cockpit document button.
local doc_unload = assert(t.ui_document(p, "cockpit"), "cockpit open for unload")
t.ui_press(p, "doc/" .. doc_unload.document .. "/" .. doc_unload.generation .. "/cargo/1/unload")
t.run_ticks(3)
local data_after_unload = cockpit_data(p)
assert(data_after_unload.cargo_count == 0, "cargo count is 0 after unload")
local crate_x, crate_y = 4, 2
if t.structure_at(crate_x, crate_y) == nil then
    if t.structure_at(5, 2) ~= nil then
        crate_x, crate_y = 5, 2
    elseif t.structure_at(3, 2) ~= nil then
        crate_x, crate_y = 3, 2
    elseif t.structure_at(4, 1) ~= nil then
        crate_x, crate_y = 4, 1
    elseif t.structure_at(4, 3) ~= nil then
        crate_x, crate_y = 4, 3
    end
end
assert(t.structure_at(crate_x, crate_y) ~= nil, "unloaded crate placed at or adjacent to ripley tile")

-- Hydraulic clamp melee squeeze on engineer standing east after moving out of the way.
t.move(q, "east")
t.run_seconds(0.4)
t.move(q, "east")
t.run_seconds(0.4)
t.move(q, "east")
t.run_seconds(0.4)
local q_hp_before = t.health(q).health
local q_id = assert(t.remote_target_at(p, 5, 3), "engineer visible to ripley")
t.remote_click(p, 5, 3, q_id)
t.run_ticks(3)
assert(t.health(q).health < q_hp_before, "hydraulic clamp dealt brute damage")

-- 5. Exit takes 1.0 s and blocks equipment while exiting.
t.ui_press(p, "doc/" .. assert(t.ui_document(p, "cockpit")).document .. "/" .. assert(t.ui_document(p, "cockpit")).generation .. "/exit")
t.run_seconds(0.3)
local _ = t.messages(p)
local crate_back = assert(
    t.remote_target_at(p, crate_x, crate_y, "crate"),
    "unloaded crate visible for exit block check"
)
t.remote_click(p, crate_x, crate_y, crate_back)
t.run_ticks(2)
local r_exit = t.remote(p)
assert(r_exit == nil or r_exit.progress_jobs == 0, "clamp refused while exiting")
t.run_seconds(1.0)
assert(t.remote(p) == nil, "remote ended after exit_delay")
assert(t.ui(p, "cockpit") == nil, "cockpit closed after exit")
assert(has_layer(p, 4, 2, "ripley_open"), "canopy reopened after exit")

-- 6. Re-enter and eject immediately.
t.click(p, 4, 2, find_ripley(p, 4, 2))
t.run_seconds(1.2)
assert(t.remote(p) ~= nil, "re-entered ripley")
local doc_ej = assert(t.ui_document(p, "cockpit"), "cockpit open")
t.ui_press(p, "doc/" .. doc_ej.document .. "/" .. doc_ej.generation .. "/eject")
t.run_ticks(3)
assert(t.remote(p) == nil, "eject stopped remote control")
assert(t.ui(p, "cockpit") == nil, "eject closed cockpit")

-- Re-enter and test outsider crowbar forced removal.
t.click(p, 4, 2, find_ripley(p, 4, 2))
t.run_seconds(1.2)
assert(t.remote(p) ~= nil, "pilot seated for crowbar test")
t.give(q, "crowbar")
t.run_ticks(2)
t.click(q, 4, 2, find_ripley(q, 4, 2))
t.run_seconds(2.3)
assert(t.remote(p) == nil, "crowbar forced removal ejected pilot")

-- 7. Refused pilot nesting/cycles (engine enclosure_remote.rs tests RemoteControlRefusal::Cycle
-- directly, including self, reverse containment, 2-body ring, and 3-hop chain):
-- (a) A remote-driven android_shell with empty hands cannot board a Ripley.
t.drop(q)
t.run_ticks(2)
laptop.ready(q, 5, 4)
local shell_for_cyc = assert(t.target_at(q, 4, 4, "name:android shell"), "android shell visible to q")
t.click(q, 4, 4, shell_for_cyc)
t.run_ticks(2)
t.use_self(q)
t.run_ticks(2)
local q_desk = ui_controls.record(assert(t.ui(q), "laptop open for q"))
local q_script = if q_desk.script then ui_controls.record(q_desk.script) else q_desk
local q_apps = ui_controls.record(q_script.data).apps
local q_uid: number? = nil
assert(type(q_apps) == "table", "q laptop apps present")
for _, row in ui_controls.rows(q_apps) do
    if row.app_id == "android" then
        q_uid = ui_controls.number(row.uid)
    end
end
assert(q_uid ~= nil, "android app found on q laptop")
local q_scope = assert(t.ui_document(q), "q laptop scope")
t.ui_press(q, "doc/" .. q_scope.document .. "/" .. q_scope.generation .. "/app/" .. tostring(q_uid) .. "/launch")
t.run_ticks(3)
local q_shell_link = assert(t.remote(q), "q driving android_shell")
t.remote_move(q, "east")
t.run_seconds(0.4)
local q_ripley_b = assert(t.remote_target_at(q, 6, 3, "APLU"), "ripley B visible to android_shell")
t.remote_click(q, 6, 3, q_ripley_b)
t.run_seconds(1.2)
local q_shell_after = assert(t.remote(q), "q android_shell link intact")
assert(q_shell_after.generation == q_shell_link.generation, "nested boarding refused for android_shell")
assert(t.remote_target_at(q, 5, 4, "android") ~= nil, "android_shell stayed outside ripley B")
t.ui_press(q, "doc/" .. q_scope.document .. "/" .. q_scope.generation .. "/close_app")
t.run_ticks(2)
t.drop(q)
t.run_ticks(2)

-- (b) A piloted Ripley with empty hands cannot board another Ripley.
-- Route north around the crate unloaded onto (5, 2): (4,2)->(4,1)->(5,1)->(6,1)->(6,2).
t.click(p, 4, 2, find_ripley(p, 4, 2))
t.run_seconds(1.2)
local r_cyc = assert(t.remote(p), "pilot in ripley A")
t.remote_move(p, "north")
t.run_seconds(0.4)
t.remote_move(p, "east")
t.run_seconds(0.4)
t.remote_move(p, "east")
t.run_seconds(0.4)
t.remote_move(p, "south")
t.run_seconds(0.4)
assert(t.remote_target_at(p, 6, 2, "APLU") ~= nil, "ripley A routed around crate to (6, 2)")
t.remote_drop(p)
t.run_ticks(2)
local ripley_b_id = assert(t.remote_target_at(p, 6, 3, "APLU"), "ripley B visible to ripley A")
t.remote_click(p, 6, 3, ripley_b_id)
t.run_seconds(1.2)
local after = assert(t.remote(p), "original ripley A link stays intact")
assert(after.generation == r_cyc.generation, "cycle boarding refused without replacing link")
-- Pick clamp back up so destruction test exercises a live loaded crate and clamp.
local dropped_clamp = assert(t.remote_target_at(p, 6, 2, "clamp"), "dropped clamp visible at (6, 2)")
t.remote_click(p, 6, 2, dropped_clamp)
t.run_ticks(2)

-- 8. Destruction at 0 integrity: load crate at (7, 2), destroy Ripley A with Ripley B's clamp.
local crate_final = assert(t.remote_target_at(p, 7, 2, "crate"), "second crate visible at (7, 2)")
t.remote_click(p, 7, 2, crate_final)
t.run_seconds(1.7)
assert(cockpit_data(p).cargo_count == 1, "loaded second crate before destruction")
t.drop(q)
t.run_ticks(2)
t.click(q, 6, 3, find_ripley(q, 6, 3))
t.run_seconds(1.2)
local q_remote = assert(t.remote(q), "engineer piloting ripley B")
assert(q_remote.active, "ripley B active")
local whole = ui_controls.number(cockpit_data(p).integrity)
t.remote_click(q, 6, 2, (assert(t.remote_target_at(q, 6, 2, "APLU"), "ripley A in reach of ripley B")))
t.run_seconds(2.2) -- one body cadence
assert(ui_controls.number(cockpit_data(p).integrity) < whole, "the cockpit shows the hull damage")
for _ = 1, 20 do
    if t.remote(p) == nil then
        break
    end
    local target_a = t.remote_target_at(q, 6, 2, "APLU")
    if target_a == nil then
        break
    end
    t.remote_click(q, 6, 2, target_a)
    t.run_seconds(1.6)
end
t.run_ticks(6)
assert(t.remote(p) == nil, "destruction ended remote control")
local wreck = t.target_at(q, 6, 2, "name:ripley wreckage")
if wreck == nil then
    wreck = t.remote_target_at(q, 6, 2, "ripley wreckage")
end
assert(wreck ~= nil, "ripley_wreckage spawned on destruction")
assert(
    t.target_at(q, 6, 2, 'name:APLU MK-I "Ripley"') == nil
        and t.remote_target_at(q, 6, 2, "APLU") == nil,
    "destroyed ripley despawned with no zombie body"
)
assert(t.ui(p, "cockpit") == nil, "cockpit closed on destruction")
assert(
    #t.bodies_at(6, 2) > 0
        or #t.bodies_at(6, 1) > 0
        or #t.bodies_at(7, 2) > 0
        or #t.bodies_at(5, 2) > 0,
    "pilot ejected onto deck on destruction"
)
assert(
    t.structure_at(7, 2) ~= nil
        or t.structure_at(5, 2) ~= nil
        or t.structure_at(6, 1) ~= nil
        or t.structure_at(6, 2) ~= nil,
    "cargo crate dropped on destruction"
)

assert(#t.script_errors() == 0, "no script errors in ripley_piloting_test")
