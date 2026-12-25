-- A deck with holes in it flies like a whole one. On solid ground the ground is
-- the floor of a hole: what stands there falls back onto it as the ship leaves,
-- and the ship crushes whoever is under it, hole or not, when it comes down.
local bench = require("@helpers/shuttle_bench")

-- The decks of the two ships, bow first: "o" is a floor.
local LINER = {
    "  ##o##  ", " ##ooo## ", "####o####", "#ooooooo#", "#ooooooo#", "#ooooooo#", "###ooo###",
    "#ooooooo#", "#ooooooo#", "#ooooooo#", "#########", "##ooooo##", " ooooooo ",
}
local COURIER = {
    "  #o#  ", " #ooo# ", "###o###", "#ooooo#", "#ooooo#", "#ooooo#", "#ooooo#", "#ooooo#", "#######",
    "##ooo##", " ooooo ",
}

-- Cuts away a deck whose gate is at a tile, bow north or east: every floor that
-- no cable or pipe lies on.
local function strip(rows: { string }, gate_x: number, gate_y: number, level: number, east: boolean): ()
    local opened, floors = 0, 0
    for index, row in rows do
        for column = 1, #row do
            if string.sub(row, column, column) == "o" then
                local dx, dy = column - 1 - #row // 2, index - 1
                local x = if east then gate_x - dy else gate_x + dx
                local y = if east then gate_y + dx else gate_y + dy
                local cut, changed = pcall(t.set_composition, x, y, "open", level, nil)
                floors += 1
                opened += if cut and changed then 1 else 0
            end
        end
    end
    assert(opened * 3 >= floors * 2, `{opened} of {floors} floors opened`)
end

local function until_moved(count: number, limit_seconds: number): SpecLedgerRow
    for _ = 1, limit_seconds * t.tick_hz() do
        if #t.ledger_rows("region_moved") >= count then
            break
        end
        t.run_ticks(1)
    end
    bench.clean()
    return assert(t.ledger_rows("region_moved")[count], `move {count} within {limit_seconds} s`)
end

local function put(player: number, x: number, y: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = 0 } } })
    t.run_ticks(2)
end

-- Up and down again. Returns when each launch and landing was, from the start.
local function round_trip(caller: number): { number }
    local start = t.now()
    bench.use(caller, 8, 20, "berth_console")
    until_moved(1, 20)
    until_moved(2, bench.FLIGHT_SECONDS + 1)
    t.run_seconds(3)
    bench.use(caller, 8, 20, "berth_console")
    until_moved(3, 20)
    until_moved(4, bench.FLIGHT_SECONDS + 1)
    local ticks: { number } = {}
    for index, row in t.ledger_rows("region_moved") do
        ticks[index] = row.tick - start
    end
    return ticks
end

-- A liner with no deck left on either level keeps the times of a whole one, and
-- the machines whose floor is gone stay where they stood.
local whole = round_trip(bench.world("b", 9, 13))
local caller = bench.world("b", 9, 13)
local panel = assert(t.structure_at(6, 24)).id
strip(LINER, 7, 21, 1, false)
assert(string.find(bench.read(caller), "The hull is open", 1, true), "the controls miss the roof")
strip(LINER, 7, 21, 0, false)
local stripped = round_trip(caller)
for index, tick in whole do
    assert(stripped[index] == tick, `move {index} at {stripped[index]}, not {tick}`)
end
assert(assert(t.structure_at(6, 24)).id == panel, "the machine came back")

-- Someone in the hole, and a wrench beside their feet, stay behind.
caller = bench.world("b", 9, 13)
local rider, victim = t.join(), t.join()
assert(t.set_composition(7, 27, "open", 0))
assert(t.set_composition(7, 28, "open", 0))
bench.aboard("item", "wrench", 7, 28)
put(rider, 7, 27)
t.run_seconds(1)
assert(assert(t.body(rider)).posture == "standing", "the ground bears them")
bench.use(caller, 8, 20, "berth_console")
until_moved(1, 20)
until_moved(2, bench.FLIGHT_SECONDS + 1)
local x, y = t.pos(rider)
assert(x == 7 and y == 27, `the rider is at {x},{y}`)
assert(table.find(t.items_at(7, 28, 0), "wrench"), "and the wrench")
assert(#t.ledger_rows("lunatic/tfs:crushed") == 0)

-- Under the hole when the ship comes down.
t.run_seconds(3)
bench.use(caller, 8, 20, "berth_console")
until_moved(3, 20)
t.run_seconds(bench.FLIGHT_SECONDS - 1)
put(victim, 7, 27)
local under = tostring(t.body_id(victim))
until_moved(4, 2)
t.run_seconds(1)
local crushed = t.ledger_rows("lunatic/tfs:crushed") :: any
local killed = false
for _, row in crushed do
    killed = killed or tostring(row.fields.body) == under
end
assert(killed, "a hole is no shelter")

-- A courier without a deck comes down from a berth where it lies turned, and
-- goes up again.
caller = bench.world("a", 7, 11, { terminal_faces_east = true })
strip(COURIER, 13, 12, 2, true)
until_moved(1, 12)
until_moved(2, bench.FLIGHT_SECONDS + 1)
t.run_seconds(3)
bench.use(caller, 8, 20, "berth_console")
until_moved(3, 20)
until_moved(4, bench.FLIGHT_SECONDS + 1)
