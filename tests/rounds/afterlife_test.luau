-- Whoever loses their body outright is told so and has ways on that work
-- (content/lib/rounds/afterlife.luau): under a ship, by a staff gib, and when
-- the body is simply gone.
local ui_controls = require("@helpers/ui_controls")

local function card(player: number): { [string]: unknown }?
    local state = t.ui(player, "afterlife")
    return if state then ui_controls.record(ui_controls.record(state).data) else nil
end

local function ways(player: number): string
    local ids: { string } = {}
    for _, row in ui_controls.rows(ui_controls.record(t.ui(player, "afterlife")).actions) do
        ids[#ids + 1] = ui_controls.text(row.id)
    end
    table.sort(ids)
    return table.concat(ids, " ")
end

-- The card names the cause, and has a button for each way and for nothing else.
local function told(player: number, cause: string, offered: string): ()
    local data = assert(card(player), "the dead see a card")
    assert(ui_controls.label_reference(data.cause, "pack") == "lunatic/tfs:afterlife." .. cause, cause)
    assert(ways(player) == offered, `offered "{ways(player)}", not "{offered}"`)
    for _, way in { "respawn", "observe" } do
        local drawn = ui_controls.find(player, "afterlife/" .. way) ~= nil
        assert(drawn == (string.find(offered, way, 1, true) ~= nil), `the button to {way}`)
    end
    assert(ui_controls.find(player, "target-meta") == nil, "no readings without a body")
    assert(t.ui(player, "ghost") == nil and t.ui(player, "observe") == nil, "no way out of a body that is gone")
end

local function press(player: number, way: string): ()
    ui_controls.press(player, "afterlife/" .. way)
    t.run_ticks(4)
end

local function dead(player: number): boolean
    return not pcall(t.body, player)
end

local function gib(staff: number, player: number): ()
    assert(t.staff_action(staff, "lunatic/tfs:body_gib", { target = t.body_id(player) }).ok)
    t.run_ticks(2)
    assert(dead(player), "nothing is left")
end

local function alive_on_foot(player: number): ()
    local body = assert(t.body(player))
    assert(body.plan == "human" and body.animate and body.controllable, `a new body, not {body.plan}`)
    assert(t.ui(player, "afterlife") == nil, "and the card is gone")
    -- Nor do they count as dead: no second new life, and no dead chat.
    t.run_seconds(5)
    assert(ui_controls.find(player, "respawn") == nil, "a living player is not offered a respawn")
    local kept = t.body_id(player)
    t.respawn(player)
    t.run_ticks(2)
    assert(t.body_id(player) == kept, "and cannot have one")
    t.say(player, "alive")
    t.run_ticks(2)
    local routes = t.ledger_rows("LineRouted") :: any
    assert(#routes == 0 or routes[#routes].channel ~= "Dead", "the living speak aloud")
end

local function live_on_reconnect(player: number): ()
    local body = assert(t.body(player), "the reconnected player has a body on the first frame")
    assert(body.plan == "human" and body.animate and body.controllable, "the reconnected body is alive")
    assert(t.ui(player, "afterlife") == nil, "the reconnected player has no afterlife card")
end

local function disconnect_across_second(player: number): ()
    t.disconnect(player)
    local hz = t.tick_hz()
    t.run_ticks(2 * hz - t.now() % hz + 5)
end

-- Free Build, the yard: somebody calls the liner and stands still under it.
t.world_file("shuttle_yard.ron", 0, "free_build")
local caller, victim = t.join(), t.join()
t.run_seconds(1)
local hall_x, hall_y = t.pos(victim)
t.staff_edit({ Move = { target = t.body_id(caller), pos = { x = 29, y = 45, z = 0 } } })
t.run_seconds(1)
local function call(): ()
    t.click(caller, 29, 44, (assert(t.target_at(caller, 29, 44, "berth_console"))))
end
local function landed(): boolean
    for _, row in t.ledger_rows("region_moved") :: any do
        if row.placement == "departures" and row.target_site == "apron_b" then
            return true
        end
    end
    return false
end
call()
t.run_seconds(24)
t.staff_edit({ Move = { target = t.body_id(victim), pos = { x = 30, y = 37, z = 0 } } })
call()
for _ = 1, 160 do
    if landed() then
        break
    end
    t.run_seconds(0.25)
end
assert(landed() and dead(victim), "the liner is down and the victim is dead")
told(victim, "crushed_liner", "observe respawn")
t.run_seconds(3)
told(victim, "crushed_liner", "observe respawn")

-- A second of looking round, then back on foot in the hall.
press(victim, "observe")
assert(assert(t.body(victim)).plan == "observer", "the dead look on")
told(victim, "crushed_liner", "respawn")
t.run_seconds(5)
assert(assert(t.body(victim)).plan == "observer", "and nothing takes that away")
press(victim, "respawn")
alive_on_foot(victim)
local x, y = t.pos(victim)
assert(math.abs(x - hall_x) + math.abs(y - hall_y) < 12, `in the hall, not at {x},{y}`)

-- A staff gib, and a body that is deleted with no word of why. Two looks round
-- are all a player gets; after them only the new life is offered.
gib(caller, victim)
told(victim, "gibbed", "observe respawn")
press(victim, "observe")
press(victim, "respawn")
alive_on_foot(victim)
t.staff_edit({ Delete = { target = t.body_id(victim) } })
t.run_seconds(2)
assert(dead(victim))
told(victim, "gone", "respawn")

press(victim, "respawn")
alive_on_foot(victim)

-- Whoever leaves dead and comes back begins anew: every connection to this mode
-- gets a body.
local PROFILE = string.rep("a", 64)
local function reconnect_free_build(player: number): number
    local refused = #t.ledger_rows("script_effect_refused")
    disconnect_across_second(player)
    assert(#t.ledger_rows("script_effect_refused") == refused, "no refused effects while disconnected")
    local reconnected = t.connect(PROFILE)
    live_on_reconnect(reconnected)
    assert(#t.ledger_rows("script_effect_refused") == refused, "no refused effects on reconnect")
    return reconnected
end

local returning = t.connect(PROFILE)
t.run_seconds(1)
live_on_reconnect(returning)
local live_body_before_disconnect = t.body_id(returning)
returning = reconnect_free_build(returning)
assert(t.body_id(returning) ~= live_body_before_disconnect, "the live reconnect gets a replacement body")

-- Death still means a new life in Free Build, on the first reconnect frame.
gib(caller, returning)
returning = reconnect_free_build(returning)
alive_on_foot(returning)

-- In Free Build, a dead observer's next connection begins with a new life.
gib(caller, returning)
press(returning, "observe")
assert(assert(t.body(returning)).plan == "observer", "the dead can observe in Free Build")
returning = reconnect_free_build(returning)
assert(#t.script_errors() == 0)

-- The station: a new life begins at the job board, which waits until it is asked
-- for. The board takes nobody who still looks round, so that ends first.
t.world_file("shuttle_yard.ron", 0, "space_station")
local crew, warden = t.join("assistant"), t.join("engineer")
t.run_seconds(1)
gib(warden, crew)
told(crew, "gibbed", "observe respawn")
assert(ui_controls.find(crew, "job/engineer") == nil, "the board does not cover what happened")
press(crew, "observe")
assert(assert(t.body(crew)).plan == "observer", "observing works here too")
press(crew, "respawn")
t.run_seconds(1)
assert(dead(crew) and ui_controls.find(crew, "afterlife/respawn") == nil)
ui_controls.press(crew, "job/medic")
t.run_seconds(1)
alive_on_foot(crew)
assert(t.worn(crew).id ~= nil, "dressed for the job")

-- Here the dead come back dead, and find the card again.
returning = t.connect(PROFILE)
t.run_seconds(1)
t.ui_press(returning, "job/assistant")
t.run_seconds(1)
gib(warden, returning)
disconnect_across_second(returning)
returning = t.connect(PROFILE)
told(returning, "gibbed", "observe respawn")
press(returning, "observe")
assert(assert(t.body(returning)).plan == "observer", "the dead can look on")
disconnect_across_second(returning)
returning = t.connect(PROFILE)
assert(assert(t.body(returning)).plan == "observer", "the reconnect stays in the observer")
assert(t.ui(returning, "afterlife") ~= nil and ways(returning) == "respawn", "only respawn remains after observing")
press(returning, "respawn")
ui_controls.press(returning, "job/assistant")
t.run_seconds(1)
alive_on_foot(returning)
assert(#t.script_errors() == 0)
