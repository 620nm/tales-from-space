-- Late-join crew screen (`content/lib/crew/join_board.luau`):
-- opens in every phase with `join` declared (R9), enforces role caps and
-- serialized claims, clears refused claims via `entity.spawn.done.seat` (R4),
-- keeps slots across death and frees them on return to lobby so the surviving
-- `crew` screen seats a fresh body (R9), dresses kits and rows `joined_job`
-- once, honors draft names vs generated names (§2.1), absorbs a 5 s flood on a
-- full role without starving `clock.second` or burning tick fuel (R8), and
-- keeps crew internal state server-only (C11). `round.end` retirement and
-- grace behavior are verified in `tests/rounds/late_join_end_test.luau`.
local MAP = [==[(
    name: "crew screen bay",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [
                (1, 1, "player_spawn"),
                (2, 1, "player_spawn"),
                (5, 1, "player_spawn", { "jobs": "ai" }),
                (5, 1, "access_point", { "device_link_1": "network_card" }),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]

type Dict = { [string]: unknown }

local function as_dict(value: unknown): Dict?
    return if type(value) == "table" then value :: Dict else nil
end

local function crew_state(player: number): Dict?
    return as_dict(t.ui(player, "crew"))
end

local function crew_data(player: number): Dict?
    local state = crew_state(player)
    return if state ~= nil then as_dict(state.data) else nil
end

local function join_declared(player: number): boolean
    local state = crew_state(player)
    local actions = if state ~= nil then state.actions else nil
    if type(actions) ~= "table" then
        return false
    end
    for _, item in ipairs(actions :: { unknown }) do
        local row = as_dict(item)
        if row ~= nil and row.id == "join" then
            return true
        end
    end
    return false
end

local function note_key(player: number): string?
    local view = crew_data(player)
    local note = if view ~= nil then as_dict(view.note) else nil
    local keyed = if note ~= nil then as_dict(note.keyed) else nil
    local ref = if keyed ~= nil then as_dict(keyed.reference) else nil
    local pack = if ref ~= nil then ref.pack else nil
    return if type(pack) == "string" then pack else nil
end

local function role_taken(player: number, id: string): number?
    local view = crew_data(player)
    local raw_roles = if view ~= nil then view.roles else nil
    if type(raw_roles) ~= "table" then
        return nil
    end
    for _, item in ipairs(raw_roles :: { unknown }) do
        local row = as_dict(item)
        if row ~= nil and row.id == id and type(row.taken) == "number" then
            return row.taken
        end
    end
    return nil
end

local function step(player: number, dir: "north" | "south" | "east" | "west"): ()
    t.move(player, dir)
    t.run_ticks(8)
end

local function body_name(player: number): string
    local id = t.body_id(player)
    local x, y = t.pos(player)
    for _, entry in ipairs(t.bodies_at(x, y)) do
        if entry.id == id then
            return entry.name
        end
    end
    error("seated body missing at player position")
end

local function prepare_captain(captain: number): ()
    assert(t.prepare(captain, {
        name = "Alice Captain",
        choices = { ranked = { "captain" }, fallback = false },
    }))
    assert(t.ready(captain))
end

t.world(MAP, 11, "space_station")
local captain = t.connect()
local joiner = t.connect()

-- Opened on connect while preparing, with `join` already declared (R9).
local prep_doc = assert(t.ui_document(joiner, "crew"), "crew document opens during preparing")
assert(prep_doc.generation >= 1, "crew document carries a live generation while preparing")
assert(join_declared(joiner), "join action is declared while preparing")
local prep_view = assert(crew_data(joiner), "crew view disclosed while preparing")
assert(
    prep_view.playing == false and prep_view.generated_name == true,
    "preparing view marks non-playing and generated-name note"
)

-- While preparing, the UI renders preparation panels rather than late-join buttons.
assert(not pcall(function()
    t.ui_press(joiner, "job/assistant")
end), "preparing UI hides late-join buttons")

prepare_captain(captain)
t.preparation_steps(120 * t.tick_hz())
assert(t.round_status().phase == "playing", "cohort starts the round")
assert(#t.ledger_rows("lunatic/tfs:joined_job") == 1, "cohort records joined_job once")

-- Step captain off the spawn markers so (1, 1) and (2, 1) are clear for late joiners.
step(captain, "south")
step(captain, "east")
step(captain, "east")

-- R9: the seated player's `crew` participant document survives cohort admission with `join` declared.
local seated_doc = assert(t.ui_document(captain, "crew"), "crew document survives cohort seat")
assert(seated_doc.document >= 0 and seated_doc.generation >= 1, "seated crew document stays open")
assert(join_declared(captain), "join action stays declared when seated")

-- While seated, the UI hides the late-join buttons even though `crew` stays open.
local bodies_before_seated_press = #t.ledger_rows("BodySpawned")
assert(not pcall(function()
    t.ui_press(captain, "job/assistant")
end), "seated UI hides late-join buttons")
assert(#t.ledger_rows("BodySpawned") == bodies_before_seated_press, "seated press spawns no body")

-- Cohort admission committed the captain claim in `round.start` BEFORE
-- `player.join.done` (`lunatic/tfs:joined_job`) ran, closing the M2 gap.
local round_start_row: SpecLedgerRow? = nil
for _, row in ipairs(t.ledger_rows("ScriptProvenance")) do
    local provenance = as_dict(row.provenance)
    local hops = if provenance ~= nil and type(provenance.hops) == "table"
        then provenance.hops :: { unknown }
        else nil
    local first_hop = if hops ~= nil then as_dict(hops[1]) else nil
    if first_hop ~= nil and first_hop.boundary == "round.start" then
        round_start_row = row
        break
    end
end
local joined_job_row = assert(t.ledger_rows("lunatic/tfs:joined_job")[1], "joined_job row present")
assert(
    round_start_row ~= nil and joined_job_row.cause ~= nil and round_start_row.seq < joined_job_row.cause,
    "cohort role claim commits in round.start before player.join.done runs (M2)"
)
assert(role_taken(joiner, "captain") == 1, "cohort admission increments captain taken count")
assert(role_taken(joiner, "assistant") == 0, "unclaimed roles remain at zero")

-- Capped role (`captain`, cap = 1): second joiner pressing `job/captain` sees `full`.
t.ui_press(joiner, "job/captain")
t.run_ticks(1)
assert(not pcall(t.body, joiner), "capped joiner stays bodiless")
assert(note_key(joiner) == "lunatic/tfs:ui.crew.full", "capped role reports full")

-- The engineer connects first but waits for the medic to board. This puts
-- the unassigned Mind ahead of a role holder in the next census.
local named = t.connect()
t.run_ticks(1)

-- Serialized claim + cap in one tick: two bodiless players pressing `job/medic` (cap = 1)
-- in the same tick seat exactly one medic; the second sees `full`.
-- Caution C2: `sim.body.spawn{ kit }` mints and equips the kit BEFORE `entity.spawn.done`
-- (`joined_job`) runs, with zero post-spawn `sim.body.dress` tick.
local medic_a = t.connect()
local medic_b = t.connect()
t.run_ticks(1)
local joined_before_medic = #t.ledger_rows("lunatic/tfs:joined_job")
local items_before_medic = #t.ledger_rows("ItemSpawned")
local dressed_before_medic = #t.ledger_rows("Dressed")
t.ui_press(medic_a, "job/medic")
t.ui_press(medic_b, "job/medic")
t.run_ticks(1)
local medic_body = assert(t.body(medic_a), "first medic claimant is seated on the first tick")
assert(medic_body.animate and #body_name(medic_a) > 0, "first-time joiner without draft gets a generated crew name")
assert(t.worn(medic_a).id == "id_medical", "joined medic arrives already wearing the medic kit (C2)")
assert(#t.ledger_rows("Dressed") == dressed_before_medic, "late join needs no post-spawn sim.body.dress")
local medic_joined_rows = t.ledger_rows("lunatic/tfs:joined_job")
assert(
    #medic_joined_rows == joined_before_medic + 1,
    "seat admission records joined_job once without double-recording on mode join.done"
)
local medic_joined = assert(medic_joined_rows[#medic_joined_rows])
local medic_items = t.ledger_rows("ItemSpawned")
assert(#medic_items > items_before_medic, "medic kit items minted during body.spawn")
for idx = items_before_medic + 1, #medic_items do
    assert(
        medic_items[idx].seq < medic_joined.seq,
        "kit items mint before entity.spawn.done records joined_job (C2)"
    )
end
t.run_seconds(1)
assert(not pcall(t.body, medic_b), "second medic claimant in the same tick stays bodiless")
assert(note_key(medic_b) == "lunatic/tfs:ui.crew.full", "concurrent second claimant sees full")
assert(role_taken(joiner, "medic") == 1, "medic taken count is 1")
step(medic_a, "south")
step(medic_a, "east")

-- Draft name (§2.1): a late joiner with an accepted draft boards under that exact name,
-- and keeps it across death and return-to-lobby without retyping.
assert(role_taken(joiner, "engineer") == 0, "the census sees no engineer before the draft")
assert(t.prepare(named, {
    name = "Grace Engineer",
    choices = { ranked = { "engineer" }, fallback = true },
}))
t.run_ticks(1)
t.ui_press(named, "job/engineer")
t.run_seconds(1)
assert(assert(t.body(named), "drafted engineer is seated").animate)
assert(body_name(named) == "Grace Engineer", "late joiner uses accepted draft name")
assert(t.worn(named).id == "id_engineering", "late-joined engineer wears engineering kit")
assert(role_taken(joiner, "engineer") == 1, "engineer count increments to 1")
step(named, "south")

-- Slot semantics + R9: death keeps the slot consumed; `t.respawn` frees it while
-- keeping the `crew` participant document open so pressing `join` again seats a new body
-- without reconnecting (and preserves the account's draft name).
local first_medic_id = t.body_id(medic_a)
t.set_health(medic_a, { oxy = 500 })
assert(assert(t.body(medic_a)).animate == false, "medic died")
assert(role_taken(joiner, "medic") == 1, "death keeps the role slot consumed")

local doc_before_respawn = assert(t.ui_document(medic_a, "crew"))
t.respawn(medic_a)
t.run_seconds(1)
assert(not pcall(t.body, medic_a), "respawn in persistent mode returns session to lobby")
assert(role_taken(joiner, "medic") == 0, "return to lobby frees the role slot")
local doc_after_respawn = assert(t.ui_document(medic_a, "crew"), "crew document survives return to lobby (R9)")
assert(
    doc_after_respawn.document == doc_before_respawn.document and join_declared(medic_a),
    "surviving crew document keeps its id and declared join action"
)
t.ui_press(medic_a, "job/medic")
t.run_seconds(1)
assert(assert(t.body(medic_a)).animate, "pressing join on surviving crew screen seats a fresh body")
local second_medic_id = t.body_id(medic_a)
assert(second_medic_id ~= first_medic_id, "fresh life gets a fresh body")
assert(role_taken(joiner, "medic") == 1, "re-joined medic re-claims the slot")
step(medic_a, "south")

-- M1: destroying a seated body WITHOUT return to lobby frees the role claim and
-- lets THAT same player rejoin from their surviving crew screen on the same Mind.
assert(
    t.staff_action(medic_a, "lunatic/tfs:body_gib", { target = t.body_id(medic_a) }).ok,
    "gib destroys seated medic body without return to lobby"
)
t.run_seconds(1)
assert(not pcall(t.body, medic_a), "gibbed player has no body")
assert(role_taken(medic_a, "medic") == 0, "destroying body frees medic slot for that player")
assert(role_taken(joiner, "medic") == 0, "destroying body frees medic slot on other boards")
-- The board waits behind the card that says what happened.
t.ui_press(medic_a, "afterlife/respawn")
t.run_ticks(2)
t.ui_press(medic_a, "job/medic")
t.run_seconds(1)
assert(assert(t.body(medic_a), "gibbed player rejoins medic without lockout").animate)
assert(t.body_id(medic_a) ~= second_medic_id, "rejoin after gib seats a new body")
assert(note_key(medic_a) == nil, "rejoin after gib clears any refusal note")
assert(role_taken(medic_a, "medic") == 1 and role_taken(joiner, "medic") == 1, "rejoin re-claims medic slot (1/1)")
step(medic_a, "south")

-- Returning player with a draft keeps their name without retyping (§2.1).
t.set_health(named, { oxy = 500 })
t.respawn(named)
t.run_seconds(1)
t.ui_press(named, "job/engineer")
t.run_ticks(1)
assert(assert(t.body(named)).animate)
assert(body_name(named) == "Grace Engineer", "returning player keeps draft name without retyping")
step(named, "south")

-- L-A: `join_board.join_refusal` refuses a bodiless Mind whose earlier body still exists
-- (`mind.prior ~= nil`) with `already_playing` before any claim or spawn, and permits the
-- press once `mind.prior` is nil (full end-to-end Sim seat + pack gib proof is in
-- `tests/fixtures/observer-lens/prior_join_refusal.luau`).
local join_board_mod = t.content_module("crew/join_board") :: any
assert(
    join_board_mod.join_refusal({ key = "mock_prior", body = nil, mind = { prior = {} } }, true, "assistant")
        == "already_playing",
    "L-A: living prior body on a bodiless Mind refuses join with already_playing"
)
assert(
    join_board_mod.join_refusal({ key = "mock_free", body = nil, mind = { prior = nil } }, true, "assistant") == nil,
    "L-A: bodiless Mind with no prior body passes join_refusal"
)

-- R4: two more engineers try the only marker. The second must wait for
-- repairs after the floor opens to space. Grace keeps her earlier claim.
assert(t.set_composition(2, 1, "wall"), "block second spawn marker so both target (1, 1)")
local c1 = t.connect()
local c2 = t.connect()
t.run_ticks(1)
t.ui_press(c1, "job/engineer")
t.run_ticks(1)
assert(assert(t.body(c1)).animate, "first new engineer seats on (1, 1)")
step(c1, "south")

assert(t.set_composition(1, 1, "bare"), "open (1, 1) to bare space")
t.ui_press(c2, "job/engineer")
t.run_seconds(1)
assert(not pcall(t.body, c2), "second new engineer has no walkable marker")
assert(note_key(c2) == "lunatic/tfs:ui.crew.no_spawn_point", "unwalkable marker surfaces no_spawn_point")
assert(role_taken(joiner, "engineer") == 2, "only Grace and the first new engineer hold claims (R4)")

-- Restore floor on (1, 1): c2's next press seats cleanly (R4).
assert(t.set_composition(1, 1, "floor"), "restore floor on (1, 1)")
t.ui_press(c2, "job/engineer")
t.run_seconds(1)
assert(assert(t.body(c2)).animate, "the refused claimant seats on retry")
assert(role_taken(joiner, "engineer") == 3, "the repaired marker admits the third engineer")
step(c2, "south")

-- A same-tick AI role claim seats one station AI core and refuses the other
-- claimant at the role cap, without applying the AI kit to a human body.
local ai_a = t.connect()
local ai_b = t.connect()
t.run_ticks(1)
local ai_items_before = #t.ledger_rows("ItemSpawned")
t.ui_press(ai_a, "job/ai")
t.ui_press(ai_b, "job/ai")
t.run_ticks(1)
local ai_a_seated = pcall(t.body, ai_a)
local ai_b_seated = pcall(t.body, ai_b)
assert(ai_a_seated ~= ai_b_seated, "same-tick AI claims admit exactly one player")
local ai_seated = if ai_a_seated then ai_a else ai_b
local ai_waiting = if ai_a_seated then ai_b else ai_a
assert(assert(t.body(ai_seated)).plan == "station_ai", "late join seats the station AI body plan")
assert(note_key(ai_waiting) == "lunatic/tfs:ui.crew.full", "second AI claimant sees the occupied cap")
assert(role_taken(joiner, "ai") == 1, "late join commits one AI role claim")
assert(t.worn(ai_seated).back == "radio_pack", "the fixed core receives its Common radio")
assert(#t.ledger_rows("ItemSpawned") == ai_items_before + 1, "both claims mint only the seated core's radio")

-- C7: block both spawn markers and verify `late_player_spawn` refuses with `no_spawn_point`.
t.run_seconds(1)
assert(t.set_composition(1, 1, "wall") and t.set_composition(2, 1, "wall"), "block both spawn markers")
t.ui_press(joiner, "job/engineer")
t.run_ticks(1)
assert(not pcall(t.body, joiner), "engineers need a usable marker")
assert(note_key(joiner) == "lunatic/tfs:ui.crew.no_spawn_point", "blocked markers report no_spawn_point")

-- R8: bodiless flooding a full role across 5 s triggers silent cooldown drops
-- surfaced once/s on `clock.second`, with zero `LimitReached` or script errors.
t.run_seconds(1)
local limits_before = #t.ledger_rows("LimitReached")
for _ = 1, 5 do
    for _ = 1, 10 do
        t.ui_press(joiner, "job/captain")
    end
    t.run_seconds(1)
end
assert(#t.ledger_rows("LimitReached") == limits_before, "5 s flood triggers no LimitReached / tick_fuel row")
assert(#t.script_errors() == 0, "5 s flood triggers no script fault or VM kill")
assert(note_key(joiner) == "lunatic/tfs:ui.crew.cooldown", "clock.second still runs and flushes the cooldown note")

-- C11: server-only crew state never leaks into client-disclosed UI trees.
local function contains_secret(value: unknown): boolean
    if type(value) == "string" then
        return string.find(value, "join_pending", 1, true) ~= nil
            or string.find(value, "join_cooldown", 1, true) ~= nil
            or string.find(value, "round_playing", 1, true) ~= nil
            or value == "lunatic/tfs:role"
    elseif type(value) == "table" then
        for k, v in pairs(value :: { [unknown]: unknown }) do
            if contains_secret(k) or contains_secret(v) then
                return true
            end
        end
    end
    return false
end

for _, session in { captain, joiner, medic_a, c1, c2, ai_a, ai_b } do
    assert(not contains_secret(t.ui_tree(session)), "UI tree never discloses server-only crew vars")
    assert(not contains_secret(t.ui(session, "crew")), "crew document never discloses server-only crew vars")
end

-- Repeat the blocked-marker case in a sealed bay with its original air.
t.world(MAP, 11, "space_station")
local leader = t.connect()
prepare_captain(leader)
t.operator("start_now")
t.run_ticks(1)
step(leader, "south")
assert(t.set_composition(1, 1, "wall") and t.set_composition(2, 1, "wall"), "block both crew markers")
local assistant = t.connect()
t.run_ticks(1)
t.ui_press(assistant, "job/assistant")
t.run_seconds(1)
assert(assert(t.body(assistant), "the fallback finds a safe tile").animate)
assert(role_taken(leader, "assistant") == 1, "the fallback claims its crew slot")
local x, y = t.pos(assistant)
assert(y ~= 1 or (x ~= 1 and x ~= 2 and x ~= 5), "the assistant lands off all markers, including the AI host")
assert(#t.bodies_at(x, y) == 1, "the assistant has a tile to themselves")
assert(assert(t.room_pressure(x, y)) > 90 and (assert(t.room_gas(x, y)).o2 or 0) > 0, "the tile holds station air")

-- Keep census timing independent of the admission cases above. A marked,
-- fitted access point can lose its floor between selection and admission.
local FITTED_HOST = [==[(
    name: "crew re-claim",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: ["######", "......", "......"],
        structures: [
            (1, 1, "player_spawn", { "jobs": "captain" }),
            (2, 1, "player_spawn", { "jobs": "ai" }),
            (2, 1, "access_point", { "device_link_1": "network_card" }),
            (0, 1, "player_spawn", { "jobs": "ai" }),
            (0, 1, "area_box", { "mount": "north", "card": "network_card" }),
        ],
    )],
    roof: ["......", "......", "......"],
)]==]
t.world(FITTED_HOST, 11, "space_station")
local holder = t.connect()
local observer = t.connect()
assert(role_taken(observer, "assistant") == 0, "the draft offers the fallback without a matching marker")
assert(role_taken(observer, "engineer") == nil, "the draft hides other jobs without a matching marker")
assert(role_taken(observer, "ai") == 0, "the draft board offers a marked fitted host")
prepare_captain(holder)
t.operator("start_now")
t.run_ticks(1)
t.ui_press(observer, "job/captain")
t.run_ticks(1)
assert(note_key(observer) == "lunatic/tfs:ui.crew.full", "observer starts at the captain cap")

-- A failed re-claim of the only held role must publish zero before the board goes idle.
assert(t.set_composition(2, 1, "wall"), "block the AI seat at the fitted access point")
assert(
    t.staff_action(holder, "lunatic/tfs:body_gib", { target = t.body_id(holder) }).ok,
    "destroy the sole held-role body before its next census"
)
t.run_ticks(2)
assert(not pcall(t.body, holder), "gibbed captain is bodiless")
t.ui_press(holder, "afterlife/respawn")
t.run_ticks(2)
local before_refusal = #t.ledger_rows("BodySpawnRefused")
t.ui_press(holder, "job/ai")
t.run_ticks(1)
local refused = t.ledger_rows("BodySpawnRefused")
assert(
    #refused == before_refusal + 1 and refused[#refused].why == "unstandable",
    "the selected AI seat fails at apply after the role re-claim"
)
assert(not pcall(t.body, holder), "failed last-role re-claim does not seat a body")
assert(note_key(holder) == "lunatic/tfs:ui.crew.no_spawn_point", "failed re-claim reports no_spawn_point")
assert(role_taken(observer, "captain") == 1, "other participant still sees the previous published claim")
t.run_seconds(1)
assert(role_taken(observer, "captain") == 0, "first census publishes the cleared last claim")
t.run_seconds(3)
assert(role_taken(observer, "captain") == 0, "several empty census seconds preserve zero claims")

t.ui_press(holder, "job/captain")
t.run_seconds(1)
assert(assert(t.body(holder), "captain can renew the claim after idle").animate)
assert(role_taken(observer, "captain") == 1, "successful renewal wakes and publishes the captain claim")

-- The open board predates removal of the marked host. Eligibility must
-- be checked again before a late join can claim that role.
assert(t.set_composition(2, 1, "floor"))
local waiting = t.connect()
t.run_ticks(1)
assert(role_taken(waiting, "ai") == 0, "another participant is watching the available AI slot")
assert(t.destroy(assert(t.target_at(holder, 2, 1, "access_point"))) == nil)
t.ui_press(observer, "job/ai")
t.run_ticks(1)
assert(not pcall(t.body, observer), "the stale AI button cannot seat a body")
assert(note_key(observer) == "lunatic/tfs:ui.crew.no_spawn_point", "the missing AI host is reported")
assert(role_taken(observer, "ai") == nil, "the refreshed board drops the AI role")
assert(role_taken(observer, "assistant") == 0, "late join keeps the fallback after the host disappears")
assert(role_taken(observer, "engineer") == nil, "late join also hides other jobs with no matching marker")
t.run_seconds(1)
assert(role_taken(waiting, "ai") == nil, "a waiting participant sees the lost host without a role count change")
local refreshed = assert(t.ui_document(waiting, "crew"))
t.run_seconds(2)
assert(assert(t.ui_document(waiting, "crew")).generation == refreshed.generation, "unchanged openings stay quiet")

-- Closing the spare box around its network card makes a new host.
t.give(holder, "crowbar")
t.click(holder, 0, 1, assert(t.target_at(holder, 0, 1, "area_box")))
t.run_seconds(2)
assert(t.target_at(holder, 0, 1, "access_point"), "the replacement host is fitted")
assert(role_taken(waiting, "ai") == 0, "the newly available role returns without another join")
