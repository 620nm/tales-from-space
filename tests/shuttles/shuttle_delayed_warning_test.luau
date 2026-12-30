-- The keeper wakes first and the warning runs late. Neither the original
-- trip nor a short timer segment can cut the notice below ten seconds.
local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")

t.use_script_limits({ max_timer_fires_per_mod_per_tick = 1, timer_delay_ceiling_secs = 9 })
local caller = bench.world("b", 9, 13)
local rider = t.join()
bench.stand(rider, 7, 29)
bench.use(caller, 8, 20, "berth_console")
t.run_seconds(30)
bench.clean()

local warned = t.ledger_rows("lunatic/tfs:landing_warned")
local moves = t.ledger_rows("region_moved")
assert(#moves == 2 and #warned == 1, "one completed warning and one landing")
local promised: number? = nil
local trip_segments = 0
for _, row in t.ledger_rows("TimerScheduled") do
    if row.timer ~= "lunatic/tfs:berth_wake" then
        continue
    end
    if row.key == "commit" and not promised then
        promised = row.tick + math.round((row.delay_ms :: number) * t.tick_hz() / 1000)
    elseif row.key == "trip" and row.tick > moves[1].tick and row.tick < moves[2].tick then
        assert((row.delay_ms :: number) <= 9000, "each remaining wait fits the limit")
        trip_segments += 1
    end
end
assert(trip_segments >= 1 and trip_segments <= 2, "one remaining leg and at most one correction for the late warning")
assert(promised and warned[1].tick > promised, "the timer limit delayed the warning")
assert(moves[2].tick >= warned[1].tick + 10 * t.tick_hz(), "the rider still gets ten seconds")
local lines = table.concat(t.messages(rider), " ")
assert(string.find(lines, "The ship lands in 10 s", 1, true), lines)

-- A manual landing holds the helm while the beacon waits for the survey.
-- Its drive and panel count from the same warning as the trip.
local _, pilot = spot.aloft()
local takeoff = assert(t.ledger_rows("region_moved")[1])
for _, row in t.ledger_rows("TimerScheduled") do
    if row.timer == "lunatic/tfs:berth_wake" and row.key == "trip" then
        assert(row.tick <= takeoff.tick, "the old automatic flight stops scheduling waits once the pilot takes over")
    end
end
spot.land(pilot)
local notice = spot.until_rows("lunatic/tfs:landing_warned", 1, 6)
t.hold_direction(pilot, "east")
t.run_seconds(0.5)
local view = spot.panel(pilot)
assert(view.setting_down and view.landing_seconds == 10 and view.speed == 0, "the helm is locked for the full descent")
t.hold_direction(pilot)
local drives = t.ledger_rows("chart_drive_started")
local descent = drives[#drives]
assert(descent.tick == notice.tick, "the ship waits over the spot for the warning")
local landing = spot.until_rows("region_moved", 2, 14)
assert(landing.tick >= notice.tick + 10 * t.tick_hz(), "manual touchdown gives the full warning")
assert(#t.ledger_rows("lunatic/tfs:landing_warned") == 1, "one warning for the spot")
bench.clean()
