-- Staging fills the timer quota. The shift must recover both deadlines,
-- and the inbound wake has only its own slot to hand to the berth.
local bench = require("@helpers/shuttle_bench")

t.use_script_limits({ default_pending_timers_per_mod = 6 })
local crew = bench.world("b", 9, 13, { mode = "space_station", space = true })
local hz = t.tick_hz()
assert(t.prepare(crew, { name = "Ada Captain", choices = { ranked = { "captain" }, fallback = false } }))
assert(t.ready(crew))
t.preparation_steps(120 * hz)
local spawn = assert(t.ledger_rows("MindSeated")[1], "the lobby seated the captain")
t.run_seconds(55 * 60 + 15)

local inbound, outbound = false, false
for _, row in t.ledger_rows("lunatic/tfs:shift_timer_refused") do
    local fields = row.fields :: { [string]: string }
    inbound = inbound or fields.key == "departures_inbound"
    outbound = outbound or fields.key == "departures_outbound"
end
assert(inbound and outbound, "both shift flight timers were refused at first")
local boarding = spawn.tick + (55 * 60 - 20) * hz
local trip = false
for _, row in t.ledger_rows("TimerScheduled") do
    if row.tick == boarding and row.timer == "lunatic/tfs:berth_wake" then
        assert(row.key == "trip", "only the trip fits at the inbound wake")
        trip = true
    end
end
assert(trip and t.door_at(7, 21), "the recovered trip brings B to the platform")
local warned = t.ledger_rows("lunatic/tfs:landing_warned")
local moves = t.ledger_rows("region_moved")
local dock = assert(moves[#moves], "B lands")
assert(#warned == 1 and dock.tick >= warned[1].tick + 10 * hz, "B gives the full landing warning")

t.run_seconds(3 * 60)
local flights = t.ledger_rows("region_moved")
local launch = assert(flights[#moves + 1], "the recovered outbound clock launches B")
assert(launch.from_site == "apron_b" and launch.target_site == "flight", "B leaves again")
assert(launch.tick == spawn.tick + 58 * 60 * hz, "B keeps the original departure time")
bench.clean()
