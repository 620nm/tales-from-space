-- The departure flight and the end of the shift share the first crew spawn's clock.
local bench = require("@helpers/shuttle_bench")

-- The landing, flying trip and five-second departure call all need
-- multiple waits without moving either end of the boarding window.
t.use_script_limits({ timer_delay_ceiling_secs = 4 })

-- Even a one-minute shift has time for two separate wakes, a full landing
-- warning, boarding and a flight back to the terminal before round end.
type DepartureTimes = {
    inbound_seconds: number,
    dock_seconds: number,
    outbound_seconds: number,
    leave_seconds: number,
}
local departures = t.content_module("shuttles/timings").departures :: (number) -> DepartureTimes
local shortest = departures(60)
assert(shortest.inbound_seconds == 5 and shortest.dock_seconds == 25)
assert(shortest.outbound_seconds == 30 and shortest.leave_seconds == 40)
assert(shortest.leave_seconds + bench.FLIGHT_SECONDS < 60, "the return flight fits")
local five = departures(5 * 60)
assert(five.dock_seconds == 25 and five.leave_seconds == 3 * 60, "only the dock time moves")
for _, minutes in { 6, 10, 90, 1440 } do
    local times = departures(minutes * 60)
    assert(times.dock_seconds == (minutes - 5) * 60 and times.leave_seconds == (minutes - 2) * 60)
    assert(times.inbound_seconds == times.dock_seconds - 20)
    assert(times.outbound_seconds == times.leave_seconds - 10)
end

local NOTICE = "The departure shuttle will arrive in 5 minutes."
local crew = bench.world("b", 9, 13, { mode = "space_station", space = true })
local hz = t.tick_hz()
assert(t.prepare(crew, { name = "Ada Captain", choices = { ranked = { "captain" }, fallback = false } }))
assert(t.ready(crew))
t.preparation_steps(120 * hz)
assert(t.round_status().phase == "playing")
local spawn = assert(t.ledger_rows("MindSeated")[1], "the lobby seated the captain")
assert(spawn.body == t.body_id(crew))

-- Staging took the only free timer when the service survey succeeded.
-- Return one slot per second and check that neither deadline moves.
do
    type Wake = { due_tick: number, armed: boolean? }
    type Wakes = { [string]: Wake }
    type Reserve = (string, number, boolean) -> boolean
    local arm = t.content_module("shift").arm_flights :: (Wakes, number, Reserve) -> boolean
    local inbound = spawn.tick + shortest.inbound_seconds * hz
    local outbound = spawn.tick + shortest.outbound_seconds * hz
    local wakes: Wakes = {
        departures_inbound = { due_tick = inbound },
        departures_outbound = { due_tick = outbound },
    }
    local now, slots = spawn.tick + hz, 0
    local booked: { [string]: number } = {}
    local function reserve(key: string, ticks: number, retry: boolean): boolean
        assert(not booked[key], "an admitted flight keeps its timer")
        if slots == 0 then
            return false
        end
        assert(retry, "the refusal was retained")
        slots -= 1
        booked[key] = now + ticks
        return true
    end
    assert(arm(wakes, now, reserve), "a full timer queue leaves both flights pending")
    assert(wakes.departures_inbound.armed == false and wakes.departures_outbound.armed == false)
    now, slots = now + hz, 1
    assert(arm(wakes, now, reserve), "one open slot leaves takeoff waiting")
    assert(booked.departures_inbound == inbound, "arrival keeps its original deadline")
    now, slots = now + hz, 1
    assert(not arm(wakes, now, reserve), "the second slot completes the schedule")
    assert(booked.departures_outbound == outbound, "takeoff keeps its original deadline")

    -- A rejected retry can outlive its deadline. A completed leg stays gone.
    local late: Wakes = { departures_outbound = { due_tick = outbound, armed = false } }
    booked = {}
    now, slots = outbound + hz, 1
    assert(not arm(late, now, reserve), "a completed flight needs no reservation")
    assert(booked.departures_outbound == now + 1, "an overdue wake gets one tick")
end

local function before(minute: number): ()
    local due = spawn.tick + minute * 60 * hz
    local left = due - 1 - t.now()
    t.run_seconds(left // hz)
    t.run_ticks(left % hz)
    assert(t.now() == due - 1, `one tick before minute {minute}`)
end

local function notices(): number
    local count = 0
    for _, line in t.messages(crew) do
        assert(
            not string.find(line, "The departure shuttle is approaching.", 1, true),
            "a five-minute notice needs no second approach announcement"
        )
        if string.find(line, NOTICE, 1, true) then
            count += 1
        end
    end
    return count
end

-- Both berths are open space until the ship brings its deck and bow hatch.
before(50)
assert(#t.composition(7, 6, 2).components > 0 and not t.door_at(7, 21), "B waits at the terminal")
assert(notices() == 0, "no early departure announcement")
t.tick()
assert(notices() == 1, "the crew gets five minutes of notice")

before(55)
assert(notices() == 0, "the inbound wake does not repeat the notice")
assert(not t.door_at(7, 21), "the pad is still empty")
t.tick()
assert(t.door_at(7, 21), "B docks at minute 55")
local warnings = t.ledger_rows("lunatic/tfs:landing_warned")
assert(#warnings == 1 and warnings[1].tick == t.now() - 10 * hz, "B gives a full warning on the shift clock")

before(58)
assert(t.door_at(7, 21), "B stays for the full boarding window")
t.tick()
assert(not t.door_at(7, 21), "B leaves at minute 58")
local moves = t.ledger_rows("region_moved")
assert(#moves >= 2, "the flight log records docking and takeoff")
local dock, launch = moves[#moves - 1], moves[#moves]
assert(dock.placement == "departures" and dock.from_site == "flight" and dock.target_site == "apron_b")
assert(launch.placement == "departures" and launch.from_site == "apron_b" and launch.target_site == "flight")
assert(dock.tick == spawn.tick + 55 * 60 * hz and launch.tick == spawn.tick + 58 * 60 * hz)

-- The trip gets the first slot. The split outbound call still fits its
-- timer payload with the trip serial and both deadlines.
local inbound = spawn.tick + (55 * 60 - 20) * hz
local outbound = launch.tick - 10 * hz
local trip_first, calls = false, 0
for _, row in t.ledger_rows("TimerScheduled") do
    if row.timer ~= "lunatic/tfs:berth_wake" then
        continue
    end
    if row.tick == inbound and not trip_first then
        assert(row.key == "trip", "the inbound trip reserves the first timer")
        trip_first = true
    elseif row.key == "call" and row.tick >= outbound and row.tick < launch.tick then
        assert(row.tick == outbound or calls > 0, "the outbound call starts at the wake")
        calls += 1
    end
end
assert(trip_first and calls == 2, "the outbound call is armed once per segment")

before(60)
assert(t.round_status().phase == "playing", "the round continues after takeoff")
t.tick()
assert(t.round_status().phase == "ending", "the shift ends at minute 60")
assert(notices() == 0, "the departure announcement does not repeat")
local requests = t.ledger_rows("RoundEndRequested")
assert(#requests == 1 and requests[1].applied == true and requests[1].grace_seconds == 0, "one immediate end")
assert(requests[1].tick == spawn.tick + 60 * 60 * hz)
bench.clean()
