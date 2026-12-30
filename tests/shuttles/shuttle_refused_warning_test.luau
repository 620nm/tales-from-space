-- There is room for the flight and its keeper, but no separate warning wake.
-- The doors and approach give back their slots before the landing.
local bench = require("@helpers/shuttle_bench")

t.use_script_limits({ default_pending_timers_per_mod = 11 })
local caller = bench.world("b", 9, 13)
local rider = t.join()
bench.stand(rider, 7, 29)
bench.use(caller, 8, 20, "berth_console")
t.run_seconds(30)
bench.clean()

local moves = t.ledger_rows("region_moved")
local launch = assert(moves[1], "the trip has a timer and takes off")
local kept = false
for _, row in t.ledger_rows("TimerScheduled") do
    if row.tick == launch.tick then
        kept = kept or row.timer == "lunatic/tfs:shuttle_keeper"
        assert(row.timer ~= "lunatic/tfs:berth_wake" or row.key ~= "commit", "the separate warning wake must be refused")
    end
end
assert(kept, "the keeper got the last spare timer")
local warned = t.ledger_rows("lunatic/tfs:landing_warned")
assert(#warned == 1 and #moves == 2, "the admitted trip delivers one warning and completes")
assert(moves[2].tick >= warned[1].tick + 10 * t.tick_hz(), "the rider has the full ten seconds")
local lines = table.concat(t.messages(rider), " ")
assert(string.find(lines, "The ship lands in 10 s", 1, true), lines)
