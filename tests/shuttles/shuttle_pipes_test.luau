local bench = require("@helpers/shuttle_bench")
local eva = require("@helpers/eva")

-- A pipe laid through the hull parts at the launch and joins what it meets at
-- the landing. It holds a ship neither on a pad nor in the air.
local ROW = 26
local timings = t.content_module("shuttles/timings") :: any

local function moves(): { any }
    return t.ledger_rows("region_moved") :: any
end

-- Puts a fitter at `x`, who lays one length on the tile to the east.
local function lay(fitter: number, x: number, y: number, z: number): ()
    t.staff_edit({ Move = { target = t.body_id(fitter), pos = { x = x, y = y, z = z } } })
    t.run_ticks(2)
    if t.hands(fitter).held ~= "pipe" then
        t.give(fitter, "pipe")
    end
    t.click_tile(fitter, x + 1, y)
    t.run_seconds(1.5)
    assert(t.conduit_instance(x + 1, y, "pipe", "l3", z), `a pipe on {x + 1},{y},{z}`)
end

-- Waits in the hall: the air through the gap would drag a fitter aboard.
local function wait_ashore(fitter: number): ()
    t.staff_edit({ Move = { target = t.body_id(fitter), pos = { x = 6, y = 18, z = 0 } } })
    t.run_ticks(2)
end

-- The window beside the cabin is out, on the hull's own edge, and one length lies
-- in the gap.
local function breached(): (number, number)
    local caller = bench.world("b", 9, 13)
    local fitter = t.join()
    eva.suit_up({ fitter })
    assert(t.set_composition(3, ROW, "plating", 0, "open"))
    t.run_ticks(2)
    lay(fitter, 2, ROW, 0)
    wait_ashore(fitter)
    return caller, fitter
end

local function until_moved(count: number, limit_seconds: number): number
    local waited = 0
    while #moves() < count and waited < limit_seconds * t.tick_hz() do
        t.run_ticks(1)
        waited += 1
    end
    assert(#moves() == count, `{#moves()} moves after {limit_seconds} s, not {count}`)
    return waited
end

bench.use(bench.world("b", 9, 13), 8, 20, "berth_console")
local on_time = until_moved(1, 10)

-- One length aboard and one on the bare ground beside it are one run.
local caller, fitter = breached()
lay(fitter, 1, ROW, 0)
wait_ashore(fitter)
assert(t.conduit_joined(3, ROW, "pipe", "l3") ~= 0, "the two lengths meet")
local witness = t.join()
eva.suit_up({ witness })
t.staff_edit({ Move = { target = t.body_id(witness), pos = { x = 0, y = ROW, z = 0 } } })
bench.use(caller, 8, 20, "berth_console")
assert(until_moved(1, 10) == on_time, "the ship leaves on its tick")
bench.clean()
t.run_seconds(1)
local heard = 0
for _, message in t.messages(witness) do
    if message == "Metal shears with a loud crack!" then
        heard += 1
    end
end
assert(heard == 1, `{heard} lines beside the torn pipe`)
local rows = t.ledger_rows("region_connections_cut") :: any
assert(#rows == 1 and #rows[1].cut == 1, "one row names one cut")
local cut = rows[1].cut[1]
assert(cut.kind == "pipe" and cut.conduit == "pipe", tostring(cut.kind))
assert(t.conduit_instance(2, ROW, "pipe", "l3", 0), "the length ashore stays")

-- One waits beside each berth while the ship is up. It lands on time at both.
caller, fitter = breached()
bench.use(caller, 8, 20, "berth_console")
until_moved(1, 10)
-- The surface length sits in the two-tile blast zone. Wait for the
-- takeoff to clear the pad before the fitter works under the engines.
t.run_seconds(timings.TAKEOFF_SECONDS)
for _, berth in { { y = 11, z = 2 }, { y = ROW, z = 0 } } do
    for x = 1, 2 do
        assert(t.set_composition(x, berth.y, "plating", berth.z))
    end
    t.run_ticks(2)
    lay(fitter, 1, berth.y, berth.z)
    wait_ashore(fitter)
end
local flight = (timings.CUE_SECONDS + bench.FLIGHT_SECONDS) * t.tick_hz()
until_moved(2, bench.FLIGHT_SECONDS)
t.run_seconds(3)
bench.use(caller, 8, 20, "berth_console")
until_moved(4, bench.FLIGHT_SECONDS + 10)
bench.clean()
local trip = moves()
assert(trip[2].target_site == "terminal_b" and trip[4].target_site == "apron_b")
assert(trip[2].tick - trip[1].tick == flight and trip[4].tick - trip[3].tick == flight, "both landings are on time")
t.run_ticks(2)
assert(t.conduit_joined(3, ROW, "pipe", "l3") ~= 0, "it joins the length that waited")
