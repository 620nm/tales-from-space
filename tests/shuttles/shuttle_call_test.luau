-- Everybody aboard reads once that the ship leaves and lands, and whoever sees it
-- from close by that it leaves. If there is a hole in its hull, the line says so.
local bench = require("@helpers/shuttle_bench")
local timings = t.content_module("shuttles/timings") :: any
local LAUNCH, LANDING = "The ship leaves in 5 s", "The ship lands in 10 s"
local BESIDE, HOLE = "The ship beside you leaves in 5 s", "a hole in its hull"
local NOTE = "The hull is open"

local function count(lines: { string }, words: string): number
    local found = 0
    for _, line in lines do
        found += if string.find(line, words, 1, true) then 1 else 0
    end
    return found
end

-- The moves of one ship. Others fly by their own timetable.
local function until_moves(placement: string, wanted: number, limit_seconds: number): any
    for _ = 0, limit_seconds * t.tick_hz() do
        local moves = {}
        for _, row in t.ledger_rows("region_moved") :: any do
            if row.placement == placement then
                moves[#moves + 1] = row
            end
        end
        if moves[wanted] then
            return moves[wanted]
        end
        t.run_ticks(1)
    end
    error(`{placement}: no move {wanted} within {limit_seconds} s`)
end

-- The liner on the ground: a passenger, somebody on the snow beside it, and one in
-- a closed room as near.
local caller = bench.world("b", 9, 13)
local rider, beside, inner = t.join(), t.join(), t.join()
for x = 0, 2 do
    for y = 30, 32 do
        if x ~= 1 or y ~= 31 then
            assert(t.set_composition(x, y, "wall", 0))
        end
    end
end
bench.stand(rider, 7, 29)
bench.stand(beside, 1, 26)
bench.stand(inner, 1, 31)
for _, player in { rider, beside, inner } do
    t.messages(player)
end
local function opened(): boolean
    t.run_ticks(2)
    return string.find(bench.read(caller), NOTE, 1, true) ~= nil
end
assert(not opened(), "the hull is whole")
-- A pane broken out of its grille: between two rooms of the cabin it is no hole, in
-- the hull it is one, until a pane stands in it again, screwed down or not.
assert(t.set_composition(5, 27, "grille", 0) and not opened(), "a pane inside the cabin")
assert(t.set_composition(3, 25, "grille", 0) and opened(), "a window in the hull")
bench.aboard("structure", "window_pane_unsealed", 3, 25)
assert(not opened(), "a loose pane holds the air")
bench.use(caller, 8, 20, "berth_console")
local launch = until_moves("departures", 1, 7)
local aboard, near = t.messages(rider), t.messages(beside)
assert(count(aboard, LAUNCH) == 1 and count(aboard, HOLE) == 0, table.concat(aboard, " "))
assert(count(near, BESIDE) == 1 and count(near, LAUNCH) == 0, table.concat(near, " "))
assert(count(t.messages(inner), "leaves") == 0, "a closed room reads nothing of a ship outside")
t.run_seconds(bench.FLIGHT_SECONDS - timings.LANDING_WARNING_SECONDS - 0.5)
assert(count(t.messages(rider), LANDING) == 0, "not yet")
local landing = until_moves("departures", 2, timings.LANDING_WARNING_SECONDS + 2)
assert(landing.tick > launch.tick)
aboard = t.messages(rider)
assert(count(aboard, LANDING) == 1 and count(aboard, LAUNCH) == 0, table.concat(aboard, " "))
bench.clean()

-- The courier of the yard leaves by its timetable. In the air a room is built onto
-- its port bow, and then the hull wall between is taken away: that is no hole. A
-- hole in the outer wall of the room is one, also with the floor gone.
t.world_file("shuttle_yard.ron", 0, "free_build")
caller, rider = t.join(), t.join()
t.run_seconds(1)
t.staff_edit({ Move = { target = t.body_id(rider), pos = { x = 10, y = 13, z = 2 } } })
until_moves("arrivals", 1, 12)
assert(count(t.messages(rider), LAUNCH) == 1, "also by the timetable")
local function lay(across: number, along: number, preset: string, up: number?): ()
    t.staff_edit({ Turf = { pos = { x = bench.SKY_X + across, y = bench.SKY_Y + along, z = up or 0 }, preset = preset } }, rider)
end
for _, cell in { { -4, 2 }, { -3, 1 }, { -4, 1 }, { -3, 0 } } do
    lay(cell[1], cell[2], "plating")
end
for _, cell in { { -4, 2 }, { -4, 1 }, { -3, 0 } } do
    lay(cell[1], cell[2], "wall")
end
lay(-3, 1, "plating", 1)
until_moves("arrivals", 2, bench.FLIGHT_SECONDS + 1)
t.run_seconds(1)
local GATE_X, GATE_Y = 10, 30
t.staff_edit({ Move = { target = t.body_id(caller), pos = { x = 11, y = 28, z = 0 } } })
t.run_ticks(2)
local function console(): string
    local target = assert(t.target_at(caller, 11, 29, "berth_console"))
    return table.concat(assert(t.examine(caller, 11, 29, target)).lines, " ")
end
for x = GATE_X - 3, GATE_X - 2 do
    assert(t.set_composition(x, GATE_Y + 2, "plating", 0, "open"))
end
t.run_ticks(2)
assert(not string.find(console(), NOTE, 1, true), "a room built on is part of the cabin")
assert(t.set_composition(GATE_X - 4, GATE_Y + 1, "open", 0))
t.run_ticks(2)
assert(string.find(console(), NOTE, 1, true), "the console says that the hull is open")
t.messages(rider)
t.click(caller, 11, 29, assert(t.target_at(caller, 11, 29, "berth_console")))
until_moves("arrivals", 3, 7)
aboard = t.messages(rider)
assert(count(aboard, LAUNCH) == 1 and count(aboard, HOLE) == 1, table.concat(aboard, " "))
local fault = t.script_errors()[1]
assert(not fault, if fault then fault.file .. " " .. fault.why else "")
