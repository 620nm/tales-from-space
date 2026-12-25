-- A terminal whose ship points east, over a pad whose ship points north. What
-- belongs to the ship and what belongs to a berth is found either way.
local bench = require("@helpers/shuttle_bench")
local timings = t.content_module("shuttles/timings") :: any

local watcher = bench.world("a", 7, 11, { terminal_faces_east = true })
local rider = t.join()

local function place(player: number, x: number, y: number, z: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = z } } })
    t.run_ticks(2)
end

local function until_moved(count: number, limit_seconds: number): SpecLedgerRow
    local rows = t.ledger_rows("region_moved")
    local waited = 0
    while #rows < count and waited < limit_seconds * t.tick_hz() do
        t.run_ticks(1)
        waited += 1
        rows = t.ledger_rows("region_moved")
    end
    bench.clean()
    assert(#rows == count, `{#rows} moves after {limit_seconds} s, not {count}`)
    return rows[count]
end

local function east(steps: number): ()
    for _ = 1, steps do
        t.move(rider, "east")
        t.run_seconds(0.5)
    end
end

-- The gate is at (13,12), the hall to its east and the cabin to its west. The
-- panel is three tiles aft of the gate and one to port: north of the aisle.
place(rider, 10, 12, 2)
local panel = assert(t.target_at(rider, 10, 11, "flight_panel"), "the panel turned with the ship")

local launch = until_moved(1, 12)
assert(launch.from_site == "terminal_a" and launch.target_site == "flight_courier")
t.run_ticks(2)
assert(assert(t.body(rider)).posture == "lying", "the rider feels a turned ship leave")
local landing = until_moved(2, bench.FLIGHT_SECONDS + 1)
assert(landing.target_site == "apron_a")
assert(landing.tick - launch.tick == (timings.CUE_SECONDS + bench.FLIGHT_SECONDS) * t.tick_hz(), "on time")
t.run_seconds(3)
for y = 20, 21 do
    local door = assert(t.door_at(7, y))
    assert(door.powered and not door.latches.bolted, "the doors open at the berth that faces north")
end

-- The same panel sends the ship back, and works again where it is turned.
assert(t.same_target(panel, assert(t.target_at(rider, 6, 24, "flight_panel"))))
bench.use(rider, 6, 24, "flight_panel")
until_moved(3, 12)
until_moved(4, bench.FLIGHT_SECONDS + 1)
-- Its map comes down turned, with its gate tile on the berth's: a quarter turn
-- about the corner puts (14, 10) of that map on (13, 12).
local courses = t.ledger_rows("chart_drive_ended") :: any
local pose = courses[#courses].at.pose
assert(pose.x == 24 and pose.y == -2 and pose.height == 2 and pose.heading ~= 0, `down at {pose.x},{pose.y}`)
t.run_ticks(2)
assert(assert(t.body(rider)).posture == "lying", "and feels it land")
t.run_seconds(3)
assert(#t.ledger_rows("lunatic/tfs:landing_warned") == 2, "each berth gave its warning")
assert(string.find(bench.read(watcher), "Berth A", 1, true) ~= nil)
assert(t.same_target(panel, assert(t.target_at(rider, 10, 11, "flight_panel"))))
bench.use(rider, 10, 11, "flight_panel")
-- There is time to walk out before it goes, through both doors.
east(1)
bench.use(rider, 12, 12, "shuttle_hatch")
t.run_seconds(0.75)
east(2)
bench.use(rider, 14, 12, "airlock")
t.run_seconds(0.75)
east(2)
local x, y = t.pos(rider)
assert(x == 15 and y == 12, `the rider is in the hall, not at {x},{y}`)
until_moved(5, 12)
-- The console there calls it back once it has landed.
until_moved(6, bench.FLIGHT_SECONDS + 1)
t.run_seconds(3)
t.move(rider, "south")
t.run_seconds(0.5)
bench.use(rider, 14, 13, "berth_console")
until_moved(7, 12)

-- A ship that starts at the other berth has never lain at the turned one. Who
-- stands under its outline there is warned and crushed, and who stands where a
-- north-facing ship would lie is not.
local caller = bench.world("b", 7, 11, { terminal_faces_east = true })
local under, beside, clear = t.join(), t.join(), t.join()
assert(t.set_composition(4, 12, "floor", 2))
assert(t.set_composition(4, 11, "floor", 2))
assert(t.set_composition(13, 18, "floor", 2))
place(under, 4, 12, 2)
place(beside, 4, 11, 2)
place(clear, 13, 18, 2)
local clear_body = t.body_id(clear)
bench.use(caller, 8, 20, "berth_console")
until_moved(1, 8)
until_moved(2, bench.FLIGHT_SECONDS + 1)
local warned = t.ledger_rows("lunatic/tfs:landing_warned")
assert(#warned == 1 and (warned[1] :: any).fields.on_pad == "2", "two people are told to clear the pad")
assert(#t.ledger_rows("lunatic/tfs:crushed") == 2, "and are crushed at the stern of the turned ship")
assert(t.body_id(clear) == clear_body and assert(t.body(clear)).animate)

-- The liner goes up to the turned berth and comes back at its own panel's call.
local pilot = bench.world("b", 9, 13, { terminal_faces_east = true })
bench.use(pilot, 8, 20, "berth_console")
until_moved(2, 8 + bench.FLIGHT_SECONDS)
t.run_seconds(3)
place(pilot, 9, 12, 2)
bench.use(pilot, 10, 11, "flight_panel")
until_moved(4, 8 + bench.FLIGHT_SECONDS)

-- The tanker starts there, and pumps its load out through the turned dock.
local loader = bench.world("c", 7, 11, { terminal_faces_east = true })
until_moved(2, 21 + bench.FLIGHT_SECONDS)
t.run_seconds(3)
bench.use(loader, 8, 20, "berth_console")
until_moved(4, 16 + bench.FLIGHT_SECONDS)
until_moved(6, 16 + bench.FLIGHT_SECONDS)
assert(string.find(bench.read(loader), "Delivered to the refinery 1000 L", 1, true), bench.read(loader))
