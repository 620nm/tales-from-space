local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")
local timings = t.content_module("shuttles/timings") :: any

-- A full tanker set down in the open neither loads nor unloads there, and nothing
-- sends it off but an order. Its call brings it to the berth that called.
local caller = bench.world("c", 7, 11)
local pilot = t.join()
t.run_seconds(37)
assert(#spot.rows("region_moved") == 2, "the tanker is at the apron")
bench.stand(pilot, 7, 24)
bench.use(caller, 8, 20, "berth_console")
spot.until_rows("region_moved", 3, 30)
t.run_seconds(2)
spot.steer(pilot)
spot.land(pilot)
local loaded = #spot.rows("matter_moved")
local down = spot.until_rows("region_moved", 4, 14)
assert(down.target_tile, "it is down at the spot")
t.run_seconds(30)
bench.clean()
assert(#spot.rows("region_moved") == 4, "it stays")
local all = spot.rows("matter_moved")
for index = loaded + 1, #all do
    assert(all[index].reason ~= "shuttle_load" and all[index].reason ~= "shuttle_unload", "no oil moves away from a berth")
end
local told = bench.read(caller)
assert(string.find(told, "set down away from its berths", 1, true), told)
bench.use(caller, 8, 20, "berth_console")
spot.until_rows("region_moved", 5, timings.IGNITION_SECONDS + 3)
local home = spot.until_rows("region_moved", 6, timings.TAKEOFF_SECONDS + timings.LANDING_SECONDS + 5)
assert(home.target_site == "apron_c", tostring(home.target_site))
