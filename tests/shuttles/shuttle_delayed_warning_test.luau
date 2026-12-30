-- With one timer per tick the keeper wakes first and the warning runs late.
-- The original trip timer must not cut short the notice aboard or on the pad.
local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")

t.use_script_limits({ max_timer_fires_per_mod_per_tick = 1 })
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
for _, row in t.ledger_rows("TimerScheduled") do
    if row.timer == "lunatic/tfs:berth_wake" and row.key == "commit" then
        promised = row.tick + math.round((row.delay_ms :: number) * t.tick_hz() / 1000)
        break
    end
end
assert(promised and warned[1].tick > promised, "the timer limit delayed the warning")
assert(moves[2].tick >= warned[1].tick + 10 * t.tick_hz(), "the rider still gets ten seconds")
local lines = table.concat(t.messages(rider), " ")
assert(string.find(lines, "The ship lands in 10 s", 1, true), lines)

-- A manual landing holds the helm while the beacon waits for the survey.
-- Its drive and panel count from the same warning as the trip.
local _, pilot = spot.aloft()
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
