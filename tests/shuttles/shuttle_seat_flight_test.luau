-- A buckled passenger stays buckled through a takeoff, the flight map and the
-- landing: the deck carries the seat and whoever it holds together.
local bench = require("@helpers/shuttle_bench")

local viewer = bench.world("a", 7, 11)
local rider = t.join()

local function until_moved(count: number): ()
    for _ = 1, 40 * t.tick_hz() do
        if #t.ledger_rows("region_moved") >= count then
            return
        end
        t.tick()
    end
    error(`the ship moved {#t.ledger_rows("region_moved")} times, not {count}: {bench.read(viewer)}`)
end

-- The courier comes down to the pad.
bench.use(viewer, 8, 20, "berth_console")
until_moved(2)
t.run_seconds(3)

t.staff_edit({ Move = { target = t.body_id(rider), pos = { x = 6, y = 25, z = 0 } } })
t.run_ticks(2)
local seat = assert(t.target_at(rider, 6, 25, "shuttle_seat"), "aboard, on a seat")
t.drag(rider, 6, 25, t.body_target(rider, rider), 6, 25, seat)
t.run_ticks(3)
assert(#t.ledger_rows("BodyFastened") == 1, "buckled in")

bench.use(viewer, 8, 20, "berth_console")
until_moved(3)
t.run_seconds(1)
assert(#t.ledger_rows("BodyUnfastened") == 0, "the takeoff leaves the hold alone")
until_moved(4)
t.run_seconds(1)
assert(#t.ledger_rows("BodyUnfastened") == 0, "and so does the landing")
local x, y = t.pos(rider)
t.move(rider, "north")
t.run_ticks(8)
local after_x, after_y = t.pos(rider)
assert(after_x == x and after_y == y, "still held in the seat")
t.click(rider, x, y, assert(t.target_at(rider, x, y, "shuttle_seat")))
t.run_ticks(3)
assert(#t.ledger_rows("BodyUnfastened") == 1, "and let out by a click")
bench.clean()
