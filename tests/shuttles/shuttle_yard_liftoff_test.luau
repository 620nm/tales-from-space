-- The yard is painted with snow outdoors, and berth B turns its liner half
-- round. Set down on that snow, the ship leaves again when it is called, and
-- does the same a second time on the same place.
local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")
local yard = require("@helpers/shuttle_yard_spot")
local timings = t.content_module("shuttles/timings") :: any
local HOME_SECONDS = timings.TAKEOFF_SECONDS + timings.LANDING_SECONDS

-- The liner's own moves. The courier keeps its timetable meanwhile.
local function moves(): { any }
    local own = {}
    for _, row in spot.rows("region_moved") do
        if row.placement == "departures" then
            table.insert(own, row)
        end
    end
    return own
end

local function until_moved(count: number, limit_seconds: number): any
    for _ = 1, limit_seconds * t.tick_hz() do
        if #moves() >= count then
            break
        end
        t.run_ticks(1)
    end
    local refused = spot.rows("region_move_refused")
    local last = refused[#refused]
    assert(#moves() == count, `{#moves()} moves, not {count}; last refusal {if last then last.refusal else "none"}`)
    return moves()[count]
end

local caller, pilot = yard.aloft()
for trip = 1, 2 do
    local done = #moves()
    if trip == 2 then
        yard.fly_out(caller, pilot)
        done += 1
    end
    spot.land(pilot)
    local down = until_moved(done + 1, timings.LANDING_WARNING_SECONDS + 4)
    assert(down.target_tile and down.target_tile.turns == 2, "in the open, turned half round")
    t.run_seconds(3)

    yard.stand(caller, 29, 45)
    bench.use(caller, 29, 44, "berth_console")
    local up = until_moved(done + 2, timings.IGNITION_SECONDS + 1)
    local home = until_moved(done + 3, HOME_SECONDS + 2)
    assert(home.target_site == "apron_b", tostring(home.target_site))
    assert(home.tick - up.tick == (timings.CUE_SECONDS + HOME_SECONDS) * t.tick_hz(), "on time")
    t.run_seconds(3)
end
assert(#t.script_errors() == 0)
