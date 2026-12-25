-- Somebody who joins late arrives aboard the arrivals ship, on the map it flies
-- on, in its air. The cohort never does, a full ship sends the next one to the
-- station, and so does a round whose only ship is the departures one.
local bench = require("@helpers/shuttle_bench")

-- The bench's one marker, a fallback on the ground.
local GROUND_X, GROUND_Y = 8, 19

local function start(letter: string): number
    local captain = bench.world(letter, 7, 11, { mode = "space_station" })
    assert(t.prepare(captain, { name = "Ada Captain", choices = { ranked = { "captain" }, fallback = false } }))
    assert(t.ready(captain))
    t.preparation_steps(120 * t.tick_hz())
    assert(t.round_status().phase == "playing")
    local x, y = t.pos(captain)
    assert(x == GROUND_X and y == GROUND_Y, `the cohort starts on the ground, not at ({x}, {y})`)
    return captain
end

local function arrive(): (number, number, number)
    local player = t.connect()
    t.received(player)
    t.run_ticks(1)
    t.ui_press(player, "job/assistant")
    t.run_ticks(2)
    local x, y = t.pos(player)
    return player, x, y
end

-- The plane a body was made on, by the engine's own row. A flight map has another
-- than the station's.
local function plane_of(player: number): unknown
    local rows = t.ledger_rows("BodySpawned") :: any
    for index = #rows, 1, -1 do
        if rows[index].target == t.body_id(player) then
            return rows[index].pos[4]
        end
    end
    error("no row for the body")
end

-- The courier's four places are the seats of its first row, four tiles aft of the gate.
local PLACES = { [-2] = true, [-1] = true, [1] = true, [2] = true }

start("a")
bench.crossing(20)
local first: number? = nil
local taken: { [number]: boolean } = {}
for _ = 1, 4 do
    local player, x, y = arrive()
    local gate_x, gate_y = bench.aloft(7, 21)
    local across = x - gate_x
    assert(y == gate_y + 4 and PLACES[across], `aboard in flight, not at ({x}, {y})`)
    assert(not taken[across], "each has a tile to themselves")
    taken[across] = true
    first = first or player
end
assert(#t.ledger_rows("region_moved") == 1, "the ship is still in the air")
local rider = assert(first)
-- The first map such a player is told of is the ship's, and what they see out of
-- it, the map below, is a frame of its own.
local maps, below = 0, false
for _, message in t.received(rider) :: any do
    maps += if message.kind == "MapEnterDocument" then 1 else 0
    below = below or (message.kind == "GridFrameDocument" and message.op ~= "clear")
end
assert(maps == 1 and below, `{maps} maps entered, and out of the windows: {below}`)
local late, late_x, late_y = arrive()
assert(late_x == GROUND_X and late_y == GROUND_Y, `a full ship leaves the ground, not ({late_x}, {late_y})`)
assert(plane_of(rider) ~= plane_of(late), "aboard is not on the station's map")

t.run_seconds(3)
local health = t.health(rider)
assert(health.oxy == 0 and health.burn == 0, `the cabin has air and warmth: {health.oxy} oxy, {health.burn} burn`)
t.run_seconds(bench.FLIGHT_SECONDS)
bench.clean()
local x, y = t.pos(rider)
assert(#t.ledger_rows("region_moved") == 2 and y == 25 and x >= 5 and x <= 9, `they land with it, at ({x}, {y})`)

-- At the upper terminal it is the same ship. A place whose floor is gone takes nobody.
start("a")
t.run_seconds(1)
local _, docked_x, docked_y = arrive()
assert(docked_y == 10 and PLACES[docked_x - 7], `aboard at the berth, not at ({docked_x}, {docked_y})`)
for across in PLACES do
    if 7 + across ~= docked_x then
        assert(t.set_composition(7 + across, 10, "bare", 2))
    end
end
local _, spared_x, spared_y = arrive()
assert(spared_x == GROUND_X and spared_y == GROUND_Y, `not over a hole at ({spared_x}, {spared_y})`)

-- On the pad, with air aboard and without.
start("a")
t.run_seconds(20 + bench.FLIGHT_SECONDS)
assert(#t.ledger_rows("region_moved") == 2, "it is down")
local _, _, fresh_y = arrive()
assert(fresh_y == 25, `the air aboard is good, but they arrive at {fresh_y}`)
for across in PLACES do
    assert(t.foul_room(7 + across, 25, "co2", 500))
end
local _, foul_x, foul_y = arrive()
assert(foul_x == GROUND_X and foul_y == GROUND_Y, `nobody arrives in bad air: ({foul_x}, {foul_y})`)

-- Ship B stands at its berth with the same markers aboard.
start("b")
local _, on_x, on_y = arrive()
assert(on_x == GROUND_X and on_y == GROUND_Y, `the departures ship takes no arrivals: ({on_x}, {on_y})`)
bench.clean()

-- Free build seats everybody by the round's own rule, which knows no arrivals.
bench.world("a", 7, 11)
bench.crossing(20)
on_x, on_y = t.pos(t.join())
assert(on_x == GROUND_X and on_y == GROUND_Y, `only the crew screen puts people aboard: ({on_x}, {on_y})`)
bench.clean()
