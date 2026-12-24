local bench = require("@helpers/shuttle_bench")
local timings = t.content_module("shuttles/timings") :: any

-- The narrow route admits the courier. An arriving cabin displaces the outside air,
-- flies over the surface on its way and waits for another request after touchdown.
local observer = bench.world("a", 7, 11)
assert(t.environment().id == "cryo_hydrocarbon")
bench.use(observer, 7, 20, "airlock")
t.run_seconds(1)
local vacant = assert(t.door_at(7, 20))
assert(vacant.latches.bolted and not vacant.moving and not vacant.open)
t.run_seconds(17)
bench.clean()
local first = t.ledger_rows("region_moved")
assert(#first == 1 and first[1].from_site == "terminal_a" and first[1].target_site == "transit_a", bench.read(observer))
-- The approach drives snow outward along both long sides of the hull, and the
-- air under and beside it stays too slow to move anyone.
local west_kg, east_kg = 0, 0
for _ = 1, 8 do
    t.run_seconds(0.5)
    local kg, east = t.loft(3, 26)
    west_kg += if east < 0 then kg else 0
    kg, east = t.loft(11, 26)
    east_kg += if east > 0 then kg else 0
    for x = 3, 11 do
        local along, across = t.wind(x, 26)
        assert(along * along + across * across < 0.01, `the landing pushes the air at {x}`)
    end
end
assert(west_kg > 0 and east_kg > 0, `snow blows off both long sides: {west_kg} and {east_kg} kg/m2`)
-- A tile laid on the landing site after launch does not hold the ship up.
assert(t.set_composition(7, 21, "floor", 0, "open"))
t.run_seconds(4)
bench.clean()
local descent = t.ledger_rows("region_moved")
assert(#descent == 2 and descent[2].target_site == "apron_a", bench.read(observer))
assert(descent[2].tick - descent[1].tick == (timings.CUE_SECONDS + bench.FLIGHT_SECONDS) * t.tick_hz())
assert(t.door_at(7, 21), "the courier has docked at the gangway")
assert(not assert(t.door_at(7, 20)).latches.bolted, "the gangway opens only after docking")

-- A bolted door at the destination still needs a working motor to receive passengers.
local waiting = bench.world("b", 9, 13, { dark_terminal = true })
bench.use(waiting, 8, 20, "berth_console")
t.run_seconds(7)
bench.clean()
assert(#t.ledger_rows("region_moved") == 0, bench.read(waiting))
assert(not assert(t.door_at(7, 20)).latches.bolted)
assert(not assert(t.door_at(7, 21)).latches.bolted)
assert(string.find(bench.read(waiting), "gangway power", 1, true), bench.read(waiting))

-- Cut power after launch. A return request must finish the approach sealed,
-- then start a second flight through the middle deck with its own full clock.
local function emergency_stop(): (number, number)
    local operator = bench.world("a", 7, 11, { electricians = true })
    local other = t.join()
    local _, row = t.pos(operator)
    if row == 4 then
        operator, other = other, operator
    end
    t.run_seconds(11)
    assert(#t.ledger_rows("region_moved") == 1)
    bench.use(operator, 8, 19, "wirecutters")
    t.click_conduit(operator, 7, 19, assert(t.conduit_instance(7, 19, "power", "l1", 0)))
    t.run_seconds(2)
    t.drop(operator)
    t.run_seconds(12)
    assert(not assert(t.door_at(7, 20)).powered)
    assert(string.find(bench.read(operator), "gangway power", 1, true), bench.read(operator))
    t.received(operator)
    t.run_seconds(timings.MARKING_PULSE_SECONDS)
    local marked = false
    for _, frame in t.received(operator) do
        marked = marked or (frame :: any).kind == "VisualEmitEvent"
    end
    assert(marked, "a holding ship keeps its outline on the pad")
    bench.use(operator, 8, 20, "berth_console")
    t.run_seconds(0.5)
    assert(assert(t.door_at(7, 20)).latches.bolted and assert(t.door_at(7, 21)).latches.bolted)
    return operator, other
end

local operator = emergency_stop()
t.run_seconds(4)
assert(not t.door_at(7, 21))
t.run_seconds(14)
bench.clean()
local emergency = t.ledger_rows("region_moved")
assert(#emergency == 4 and emergency[2].target_site == "apron_a", bench.read(operator))
assert(emergency[3].target_site == "transit_a" and emergency[4].target_site == "terminal_a")
assert(emergency[4].tick - emergency[3].tick == (timings.CUE_SECONDS + bench.FLIGHT_SECONDS) * t.tick_hz())

-- If the other gate fails during the stop, release at the repaired gate.
local below, above = emergency_stop()
bench.use(above, 8, 4, "wirecutters")
t.click_conduit(above, 7, 4, assert(t.conduit_instance(7, 4, "power", "l1", 2)))
bench.use(below, 8, 18, "cable_coil")
for _ = 1, 2 do
    t.use_self(below)
    t.run_ticks(2)
end
t.click_tile(below, 7, 19, -14, 14)
t.run_seconds(5)
bench.clean()
assert(assert(t.door_at(7, 20)).powered and not t.conduit_instance(7, 4, "power", "l1", 2))
assert(#t.ledger_rows("region_moved") == 2, bench.read(below))
assert(not assert(t.door_at(7, 20)).latches.bolted and not assert(t.door_at(7, 21)).latches.bolted)

-- A wider route starts on the planet. Take a passenger through both pressure
-- doors, use the panel aboard, then take the same cabin back.
local passenger = bench.world("b", 9, 13)
local body = t.body_id(passenger)
local function aboard(y: number): ()
    local x, row = t.pos(passenger)
    assert(x == 7 and row == y, string.format("expected (7,%d), got (%d,%d)", y, x, row))
end
local function step(direction: "west" | "south" | "north", y: number): ()
    t.move(passenger, direction)
    t.run_seconds(0.5)
    aboard(y)
end
step("west", 19)
for row = 20, 24 do
    if row == 20 or row == 21 then
        bench.use(passenger, 7, row, if row == 20 then "airlock" else "shuttle_hatch")
        t.run_seconds(0.75)
    end
    step("south", row)
end
-- A rider's posture just after the deck has moved for the nth time.
local function jolted(moves: number): string
    for _ = 1, (bench.FLIGHT_SECONDS + 5) * t.tick_hz() do
        if #t.ledger_rows("region_moved") == moves then
            break
        end
        t.run_ticks(1)
    end
    assert(#t.ledger_rows("region_moved") == moves)
    t.run_ticks(2)
    local posture = assert(t.body(passenger)).posture
    -- The hold lasts 0.3 s, but a body gets up on its next life pass.
    t.run_seconds(2.5)
    assert(assert(t.body(passenger)).posture == "standing", "the rider is soon up again")
    return posture
end
local panel = assert(t.target_at(passenger, 6, 24, "flight_panel"))
bench.use(passenger, 6, 24, "flight_panel")
bench.use(passenger, 6, 24, "flight_panel")
assert(jolted(1) == "lying", "a standing rider goes down at takeoff")
bench.clean()
aboard(39)
local moves = t.ledger_rows("region_moved")
assert(#moves == 1 and moves[1].placement == "departures" and moves[1].target_site == "transit_b")
assert(jolted(2) == "lying", "a standing rider goes down at the landing")
bench.clean()
aboard(9)
assert(t.same_target(panel, assert(t.target_at(passenger, 6, 9, "flight_panel"))))
bench.use(passenger, 6, 9, "flight_panel")
for _, direction in { "south", "west", "west" } :: { "south" | "west" } do
    t.move(passenger, direction)
    t.run_seconds(0.5)
end
assert(jolted(3) == "standing" and jolted(4) == "standing", "a jump seat holds its passenger")
bench.clean()
for _, direction in { "east", "east", "north" } :: { "east" | "north" } do
    t.move(passenger, direction)
    t.run_seconds(0.5)
end
aboard(24)
assert(t.body_id(passenger) == body)
assert(t.same_target(panel, assert(t.target_at(passenger, 6, 24, "flight_panel"))))
local flights = t.ledger_rows("region_moved")
assert(#flights == 4 and flights[2].target_site == "terminal_b" and flights[4].target_site == "apron_b")

-- The inner half of the relocated hatch answers a passenger leaving the
-- cabin. The station's gangway still has its own power after both moves.
step("north", 23)
bench.use(passenger, 7, 22, "shuttle_hatch")
t.run_seconds(0.75)
step("north", 22)
step("north", 21)
bench.use(passenger, 7, 20, "airlock")
t.run_seconds(0.75)
step("north", 20)
step("north", 19)
t.run_seconds(4)
bench.clean()
for y = 20, 22 do
    local door = assert(t.door_at(7, y))
    assert(door.powered and not door.open and not door.latches.bolted)
end
