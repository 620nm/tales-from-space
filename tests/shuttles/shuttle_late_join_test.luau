-- The cohort flies in buckled. Somebody who joins late takes a free arrivals
-- marker in breathable air aboard the same ship, else one on the station.
local bench = require("@helpers/shuttle_bench")

-- The bench's one marker, a fallback on the ground.
local GROUND_X, GROUND_Y = 8, 19
-- The courier seats four abreast, with late markers on the first row.
local PLACES = { [-2] = true, [-1] = true, [1] = true, [2] = true }

-- On a turned ship all eight harnesses count, even the four without markers.
-- A ninth player requesting fallback can still join from the crew screen.
local function full_cohort(): ()
    local crew = { bench.world("a", 7, 11, {
        mode = "space_station",
        terminal_faces_east = true,
        ground = '(9,18,"player_spawn",{"jobs":"ai"}),(9,18,"access_point",{"device_link_1":"network_card"}),',
    }) }
    local core = t.connect()
    assert(t.prepare(core, { name = "Blocked Core", choices = { ranked = { "ai" } } }))
    assert(t.ready(core))
    assert(t.set_composition(9, 18, "wall", 0), "block the AI host after the draft")
    for index = 1, 9 do
        local player = crew[index] or t.connect()
        crew[index] = player
        assert(t.prepare(player, {
            name = `Crew {index}`,
            choices = if index <= 8 then { ranked = { "assistant" } } else { fallback = true },
        }))
        assert(t.ready(player))
    end
    t.preparation_steps(120 * t.tick_hz())
    assert(t.round_status().phase == "playing", "the full flight starts")
    assert(not pcall(t.body, core), "a blocked AI host leaves the riders free to board")
    assert(#t.ledger_rows("lunatic/tfs:joined_job") == 8, "only passengers with a place board")
    assert(#t.ledger_rows("BodyFastened") == 8, "one harness for each passenger")
    local taken: { [string]: boolean } = {}
    for index = 1, 8 do
        local x, y = t.pos(crew[index])
        assert((x == 9 or x == 7) and PLACES[y - 12], `a turned seat at ({x}, {y})`)
        local key = `{x},{y}`
        assert(not taken[key], `a separate place at {key}`)
        taken[key] = true
    end
    t.run_ticks(1)
    t.ui_press(crew[9], "job/assistant")
    t.run_ticks(2)
    local x, y = t.pos(crew[9])
    assert(x == GROUND_X and y == GROUND_Y, "late entry when every seat is occupied")
    bench.clean()
end

full_cohort()

-- Other services can have many offline consoles. The first two arrivals take
-- the eastern column of A together, regardless of who wins the job draw.
local function first_column(): ()
    local consoles: { string } = {}
    for index = 0, 32 do
        consoles[#consoles + 1] = string.format(
            '(%d,%d,"berth_console","terminal_c"),', 1 + index % 11, 1 + index // 11
        )
    end
    local first = bench.world("a", 7, 11, { mode = "space_station", ground = table.concat(consoles) })
    local second = t.connect()
    for index, player in { first, second } do
        assert(t.prepare(player, { name = `Crew {index}`, choices = { ranked = { "assistant" } } }))
        assert(t.ready(player))
    end
    t.preparation_steps(120 * t.tick_hz())
    assert(#t.ledger_rows("BodyFastened") == 2, "the arrivals service has both of its consoles")
    local x1, y1 = t.pos(first)
    local x2, y2 = t.pos(second)
    assert(x1 == 9 and x2 == 9 and y1 ~= y2, `expected the east column, got ({x1}, {y1}) and ({x2}, {y2})`)
    bench.clean()
end

first_column()

local function start(letter: string): number
    local captain = bench.world(letter, 7, 11, { mode = "space_station" })
    assert(t.prepare(captain, { name = "Ada Captain", choices = { ranked = { "captain" }, fallback = false } }))
    assert(t.ready(captain))
    t.preparation_steps(120 * t.tick_hz())
    assert(t.round_status().phase == "playing")
    local x, y = t.pos(captain)
    if letter == "a" then
        assert((y == 10 or y == 12) and PLACES[x - 7], `a seat aboard at ({x}, {y})`)
        assert(#t.ledger_rows("BodyFastened") == 1, "the captain starts buckled in")
    else
        assert(x == GROUND_X and y == GROUND_Y, "the departures ship takes no cohort")
        assert(#t.ledger_rows("BodyFastened") == 0)
    end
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
    local rows = t.ledger_rows("BodySpawned")
    for index = #rows, 1, -1 do
        local row = rows[index]
        if row.target == t.body_id(player) and row.pos then
            return row.pos[4]
        end
    end
    error("no row for the body")
end

local captain = start("a")
local aboard_x, aboard_y = t.pos(captain)
local spawned = t.ledger_rows("MindSeated")[1].tick
local warned = t.ledger_rows("lunatic/tfs:landing_warned")
assert(#warned == 1 and warned[1].tick == spawned, "A warns on the first spawn")
local fields = warned[1].fields :: { [string]: string }
assert(fields.site == "apron_a" and fields.on_pad == "0", "A has surveyed an empty pad")
bench.crossing(10)
local first: number? = nil
local taken: { [number]: boolean } = {}
local places = 4
if aboard_y == 10 then
    taken[aboard_x - 7] = true
    places -= 1
end
for _ = 1, places do
    local player, x, y = arrive()
    local gate_x, gate_y = bench.aloft(7, 21)
    local across = x - gate_x
    assert(y == gate_y + 4 and PLACES[across], `aboard in flight, not at ({x}, {y})`)
    assert(not taken[across], "each has a tile to themselves")
    taken[across] = true
    first = first or player
end
-- Descent starts beyond the edge of the map. Let the ground come into view.
t.run_seconds(3)
assert(#t.ledger_rows("region_moved") == 1, "the ship is still in the air")
assert(#t.ledger_rows("BodyFastened") == 1, "late joiners can move freely")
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

local health = t.health(rider)
assert(health.oxy == 0 and health.burn == 0, `the cabin has air and warmth: {health.oxy} oxy, {health.burn} burn`)
t.run_seconds(10)
bench.clean()
local x, y = t.pos(rider)
local moves = t.ledger_rows("region_moved")
assert(#moves == 2 and y == 25 and PLACES[x - 7], `they land with it, at ({x}, {y})`)
assert(moves[2].tick == warned[1].tick + 10 * t.tick_hz(), "touchdown ten seconds after A warns")
assert(#t.ledger_rows("lunatic/tfs:landing_warned") == 1, "the flight map does not repeat the warning")
assert(#t.ledger_rows("BodyUnfastened") == 0, "the harness holds through landing")

-- The last rider releases the harness and walks through both doors.
local solo = start("a")
t.run_seconds(12)
local seat_x, seat_y = t.pos(solo)
local toward: "west" | "east" = if seat_x > 7 then "west" else "east"
t.move(solo, toward)
t.run_seconds(0.5)
local held_x, held_y = t.pos(solo)
assert(held_x == seat_x and held_y == seat_y, "the harness stops a step")
bench.use(solo, seat_x, seat_y, "shuttle_seat")
assert(#t.ledger_rows("BodyUnfastened") == 1, "one click releases the rider")
for _ = 1, math.abs(seat_x - 7) do
    t.move(solo, toward)
    t.run_seconds(0.5)
end
for row = seat_y - 1, 21, -1 do
    if row == 22 then
        bench.use(solo, 7, row, "shuttle_hatch")
        t.run_seconds(0.75)
    end
    t.move(solo, "north")
    t.run_seconds(0.5)
    local exit_x, exit_y = t.pos(solo)
    assert(exit_x == 7 and exit_y == row, `walking out at (7, {row}), reached ({exit_x}, {exit_y})`)
end
bench.use(solo, 7, 20, "airlock")
t.run_seconds(0.75)
assert(#t.ledger_rows("region_moved") == 2, "the ship waits for the rider in its hatch")
t.move(solo, "north")
local stepped_off: number? = nil
for _ = 1, t.tick_hz() do
    t.tick()
    local exit_x, exit_y = t.pos(solo)
    if exit_y <= 20 and not stepped_off then
        assert(exit_x == 7, "the rider exits through the gangway")
        stepped_off = t.now()
    end
    if #t.ledger_rows("region_moved") == 3 then
        break
    end
end
local left = t.ledger_rows("region_moved")
assert(#left == 3 and left[3].target_site == "flight", "the empty ship leaves immediately")
assert(stepped_off and left[3].tick - stepped_off <= 2, "no boarding delay after the last rider exits")
local _, outside_y = t.pos(solo)
if outside_y == 20 then
    t.move(solo, "north")
end
t.run_seconds(1)
local outside_x, shore_y = t.pos(solo)
assert(outside_x == 7 and shore_y < 20, "the rider stays ashore")
assert(#t.ledger_rows("lunatic/tfs:door_crushed") == 0, "the last rider clears the gangway")

-- The return trip never takes a new arrival away from the station.
local ashore, home_x, home_y = arrive()
assert(home_x == GROUND_X and home_y == GROUND_Y, "a late joiner misses the return flight")
t.move(ashore, "north")
t.run_seconds(0.5)
t.run_seconds(bench.FLIGHT_SECONDS + 5)
assert(t.ledger_rows("region_moved")[4].target_site == "terminal_a")
local _, back_x, back_y = arrive()
assert(back_x == GROUND_X and back_y == GROUND_Y, "no new crew stranded at the terminal")
bench.clean()

-- At the pad, a place whose floor is gone takes nobody.
start("a")
t.run_seconds(12)
local _, docked_x, docked_y = arrive()
assert(docked_y == 25 and PLACES[docked_x - 7], `aboard at the berth at ({docked_x}, {docked_y})`)
for across in PLACES do
    if 7 + across ~= docked_x then
        assert(t.set_composition(7 + across, 25, "bare", 0, "open"))
    end
end
local _, spared_x, spared_y = arrive()
assert(spared_x == GROUND_X and spared_y == GROUND_Y,
    `expected shore with one rider at ({docked_x}, {docked_y}) and holes elsewhere, got ({spared_x}, {spared_y})`)
bench.clean()

-- On the pad, with air aboard and without.
start("a")
t.run_seconds(12)
assert(#t.ledger_rows("region_moved") == 2, "it is down")
local _, _, fresh_y = arrive()
assert(fresh_y == 25, `the air aboard is good, but they arrive at {fresh_y}`)
for across in PLACES do
    assert(t.foul_room(7 + across, 25, "co2", 500))
end
local _, foul_x, foul_y = arrive()
assert(foul_x == GROUND_X and foul_y == GROUND_Y, `nobody arrives in bad air: ({foul_x}, {foul_y})`)
bench.clean()

-- An interrupted survey and a missing service can both return nil capacity.
local placement = t.content_module("preparation").placement :: (number?, boolean) -> string?
assert(placement(nil, false) == nil, "an unresolved route withholds both ground and boarding")
assert(placement(nil, true) == "ground", "a completed negative survey permits fallback")
assert(placement(0, true) == "shuttle", "a full ship still owns the spawn decision")

-- Between first spawn and its retry, even a fresh handler must withhold
-- ground before consulting the apron, which has no scheduled flight yet.
local deck = t.content_module("shuttles/arrivals").deck :: (unknown, boolean) -> (unknown, boolean)
local pending_deck, resolved = deck({}, true)
assert(pending_deck == nil and not resolved, "pending arrivals cannot authorize a late ground spawn")
local absent_deck, complete = deck(nil, false)
assert(absent_deck == nil and complete, "known absence still permits a late ground spawn")

-- A duplicate console at either end rules out A even with a ship at the terminal.
for _, duplicate in { "apron_a", "terminal_a" } do
    local grounded = bench.world("a", 7, 11, {
        mode = "space_station",
        ground = `(6,18,"berth_console","{duplicate}"),`,
    })
    local choices: { [string]: unknown } = if duplicate == "apron_a" then { ranked = { "captain" } } else { fallback = true }
    assert(t.prepare(grounded, { name = "Ada Ground", choices = choices }))
    assert(t.ready(grounded))
    t.preparation_steps(120 * t.tick_hz())
    local ground_x, ground_y = t.pos(grounded)
    assert(ground_x == GROUND_X and ground_y == GROUND_Y, `ground spawn after duplicate {duplicate}`)
    assert(#t.ledger_rows("BodyFastened") == 0)
    bench.clean()
end

-- Ship B stands at its berth with the same markers aboard.
start("b")
local _, on_x, on_y = arrive()
assert(on_x == GROUND_X and on_y == GROUND_Y, `the departures ship takes no arrivals: ({on_x}, {on_y})`)
bench.clean()

-- Free build seats everybody by the round's own rule, which knows no arrivals.
bench.world("a", 7, 11)
bench.crossing(20)
on_x, on_y = t.pos(t.join())
assert(on_x == GROUND_X and on_y == GROUND_Y, `a builder starts ashore at ({on_x}, {on_y})`)
assert(#t.ledger_rows("BodyFastened") == 0)
bench.clean()
