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

local function moves(): { SpecLedgerRow }
    return t.ledger_rows("region_moved")
end

-- Runs until the ships have moved `count` times, and answers how long it took.
local function until_moved(count: number, limit_seconds: number): number
    local waited = 0
    while #moves() < count and waited < limit_seconds * t.tick_hz() do
        t.run_ticks(1)
        waited += 1
    end
    assert(#moves() == count, `{#moves()} moves after {limit_seconds} s, not {count}`)
    return waited / t.tick_hz()
end

local function on_time(launch: number): boolean
    local rows = moves()
    return rows[launch + 1].tick - rows[launch].tick == (timings.CUE_SECONDS + bench.FLIGHT_SECONDS) * t.tick_hz()
end

-- A gate without power holds nothing. The ship lands on time, its doors stay
-- bolted, and it can leave again.
local waiting = bench.world("b", 9, 13, { dark_terminal = true })
bench.use(waiting, 8, 20, "berth_console")
until_moved(2, 25)
assert(on_time(1) and moves()[2].target_site == "terminal_b")
t.run_seconds(2)
assert(string.find(bench.read(waiting), "gate has no power", 1, true), bench.read(waiting))
bench.use(waiting, 8, 20, "berth_console")
until_moved(4, 25)
assert(moves()[4].target_site == "apron_b")
bench.clean()

-- Cutting the cable under a ship in flight does not keep it up. The doors open
-- once the cable is mended.
local operator = bench.world("a", 7, 11, { electricians = true })
local other = t.join()
local _, operator_y = t.pos(operator)
if operator_y == 4 then
    operator, other = other, operator
end
until_moved(1, 12)
bench.use(operator, 8, 19, "wirecutters")
t.click_conduit(operator, 7, 19, assert(t.conduit_instance(7, 19, "power", "l1", 0)))
t.run_seconds(2)
t.drop(operator)
t.run_seconds(3)
assert(not assert(t.door_at(7, 20)).powered)
until_moved(2, 20)
assert(on_time(1) and moves()[2].target_site == "apron_a")
t.run_seconds(3)
assert(assert(t.door_at(7, 20)).latches.bolted and assert(t.door_at(7, 21)).latches.bolted, "no way out yet")
bench.use(operator, 8, 18, "cable_coil")
for _ = 1, 2 do
    t.use_self(operator)
    t.run_ticks(2)
end
t.click_tile(operator, 7, 19, -14, 14)
t.run_seconds(4)
assert(assert(t.door_at(7, 20)).powered)
assert(not assert(t.door_at(7, 20)).latches.bolted and not assert(t.door_at(7, 21)).latches.bolted)
bench.clean()

local function place(player: number, x: number, y: number, z: number?): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = z or 0 } } })
    t.run_ticks(2)
end

-- Standing in the doors holds a launch for the grace and no longer. Whoever is
-- in the hatch goes along, whoever is in the gangway stays, and nobody is hurt.
-- A third keeps opening the gangway, which does not start the grace over.
local caller = bench.world("b", 9, 13)
local aboard_by_force, left_behind = t.join(), t.join()
place(caller, 8, 19)
bench.use(caller, 7, 20, "airlock")
t.run_seconds(0.75)
place(caller, 7, 20)
bench.use(caller, 7, 21, "shuttle_hatch")
t.run_seconds(0.75)
place(aboard_by_force, 7, 21)
place(caller, 8, 19)
place(left_behind, 7, 20)
assert(assert(t.door_at(7, 20)).open and assert(t.door_at(7, 21)).open, "both doors stand open")
local dropped: any = t.staff_edit({
    Spawn = { kind = "structure", prototype = "crate", pos = { x = 7, y = 22, z = 0 } },
})
bench.use(caller, 8, 20, "berth_console")
local held = 0
while #moves() == 0 and held < 20 * t.tick_hz() do
    if held % 10 == 0 and not assert(t.door_at(7, 20)).open then
        t.click(caller, 7, 20, assert(t.target_at(caller, 7, 20, "airlock")))
    end
    t.run_ticks(1)
    held += 1
end
bench.clean()
local latest = timings.IGNITION_SECONDS + timings.DOOR_GRACE_SECONDS + 2 * timings.DOOR_RETRY_SECONDS
assert(held <= latest * t.tick_hz(), `the ship left after {held / t.tick_hz()} s`)
assert(held > (timings.IGNITION_SECONDS + 1) * t.tick_hz(), "but gave them time")
local rider_x, rider_y = t.pos(aboard_by_force)
assert(rider_x == 7 and rider_y == 38, `whoever stood in the hatch is in the cabin, not at {rider_x},{rider_y}`)
local crate_at: any = t.inspect(assert(tonumber(dropped.entity)), "Position") :: any
assert(crate_at.x == 7 and crate_at.y >= 38, `the crate is out of the hatch too, not at {crate_at.x},{crate_at.y}`)
local left_x, left_y = t.pos(left_behind)
assert(left_x == 7 and left_y == 19, `whoever stood in the gangway is in the hall, not at {left_x},{left_y}`)
t.run_seconds(3)
local gangway = assert(t.door_at(7, 20))
assert(not gangway.open and gangway.latches.bolted, "the gangway is shut behind the ship")
assert(assert(t.body(aboard_by_force)).animate and assert(t.body(left_behind)).animate)
until_moved(2, 20)
assert(on_time(1))

-- What meets a ship on its way up is pushed aside, unharmed.
local climber = bench.world("b", 9, 13)
local perched = t.join()
assert(t.set_composition(7, 40, "floor", 1))
place(perched, 7, 40, 1)
bench.use(climber, 8, 20, "berth_console")
until_moved(1, 8)
t.run_seconds(1)
bench.clean()
assert(assert(t.body(perched)).animate and #t.ledger_rows("lunatic/tfs:crushed") == 0)

-- A ship lands whatever has gone missing while it was in the air.
for _, missing in { "flight_panel", "berth_console", "airlock", "upper_console" } do
    local viewer = bench.world("a", 7, 11)
    local upstairs, pilot = t.join(), t.join()
    place(upstairs, 8, 4, 2)
    place(pilot, 7, 10, 2)
    local gone: { [string]: SpecObservedTarget } = {
        berth_console = assert(t.target_at(viewer, 8, 20, "berth_console")),
        airlock = assert(t.target_at(viewer, 7, 20, "airlock")),
        upper_console = assert(t.target_at(upstairs, 8, 5, "berth_console")),
        flight_panel = assert(t.target_at(pilot, 6, 9, "flight_panel")),
    }
    until_moved(1, 12)
    t.run_seconds(1)
    assert(t.destroy(gone[missing]) == nil, missing)
    local latest_landing = bench.FLIGHT_SECONDS + timings.RETRY_SECONDS + 1
    until_moved(2, latest_landing)
    assert(moves()[2].target_site == "apron_a", missing)
    -- Only without the console that keeps the trip does the panel take over.
    assert(on_time(1) or missing == "berth_console", missing)
    if missing == "berth_console" then
        t.run_seconds(2 * timings.RETRY_SECONDS + 1)
        assert(#t.ledger_rows("region_move_refused") == 0, "and orders no more once it is down")
    end
end

-- Nothing built across the edge of the hull ties it down, and nothing built on
-- a pad keeps it off: a door half aboard, laid in flight, and stairs below.
local builder = bench.world("b", 9, 13)
local function put(prototype: string, x: number, y: number, z: number): ()
    local made: any = t.staff_edit({ Spawn = { kind = "structure", prototype = prototype, pos = { x = x, y = y, z = z } } })
    assert(made.entity, prototype)
end
bench.use(builder, 8, 20, "berth_console")
until_moved(1, 8)
for x = 11, 12 do
    assert(t.set_composition(x, 41, "floor", 1))
end
assert(t.set_composition(9, 10, "floor", 2))
put("airlock_wide", 11, 41, 1)
put("stairs", 9, 10, 2)
until_moved(2, bench.FLIGHT_SECONDS + 1)
bench.clean()
assert(on_time(1) and moves()[2].target_site == "terminal_b")
local down: { [string]: boolean } = {}
for _, gone in t.ledger_rows("structure_step") :: any do
    down[gone.structure] = down[gone.structure] or gone.to == "gone"
end
assert(down.airlock_wide and down.stairs, "both were taken down, on the record")

-- A berth heaped with more than one landing can push is given up after a few tries
-- for the other one. An operator need not wait for that. The consoles say so.
for _, ordered in { false, true } do
    local stranded = bench.world("b", 9, 13)
    bench.use(stranded, 8, 20, "berth_console")
    until_moved(1, 8)
    assert(t.set_composition(7, 10, "floor", 2))
    for _ = 1, 4100 do
        t.staff_edit({ Spawn = { kind = "item", prototype = "wrench", pos = { x = 7, y = 10, z = 2 } } })
    end
    t.run_seconds(bench.FLIGHT_SECONDS + 1)
    assert(#t.ledger_rows("region_move_refused") == 1)
    local told = bench.read(stranded)
    assert(string.find(told, "than the ship can push", 1, true) and string.find(told, "fly to the other berth", 1, true), told)
    if ordered then
        bench.use(stranded, 8, 20, "berth_console")
        assert(string.find(bench.read(stranded), "on its way to the other one", 1, true), bench.read(stranded))
    end
    until_moved(2, (timings.LANDING_TRIES - 1) * timings.RETRY_SECONDS + bench.FLIGHT_SECONDS)
    assert(moves()[2].target_site == "apron_b")
    assert(#t.ledger_rows("region_move_refused") == (if ordered then 1 else timings.LANDING_TRIES))
end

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
local function jolted(count: number): string
    for _ = 1, (bench.FLIGHT_SECONDS + 5) * t.tick_hz() do
        if #moves() == count then
            break
        end
        t.run_ticks(1)
    end
    assert(#moves() == count)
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
local trip = moves()
assert(#trip == 1 and trip[1].placement == "departures" and trip[1].target_site == "transit_b")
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
