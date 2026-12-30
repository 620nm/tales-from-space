-- An operator can shorten the maximum timer delay even while a ship is in
-- flight. Only a shortened wait needs its original deadline in the payload.
local shift = require("@lib/shift")
local berths = require("@lib/shuttles/berths")

local flight_wakes = {}
flight_wakes.LIFTOFF = "liftoff"
flight_wakes.TOUCHDOWN = "touchdown"
flight_wakes.TRIP = "trip"

-- The exact departure and landing stay valid across door checks and takeoff.
-- The other trip wakes belong to a particular revision of the flight.
function flight_wakes.matches(ev: TimerFirePayload, flight: berths.Flight): boolean
    local expected = if ev.key == flight_wakes.LIFTOFF then flight.launch_tick
        elseif ev.key == flight_wakes.TOUCHDOWN then flight.land_tick
        else flight.serial
    return expected == ev.payload.serial
end

-- Takes a fresh berth or keeper command. On bad_delay, try successively
-- shorter segments down to the host minimum of one second, on the same key.
function flight_wakes.schedule(command: TimerScheduleCommand, due_tick: number?): boolean
    local refused = sim.timer.schedule(command)
    local seconds = command.delay_seconds
    if refused ~= "bad_delay" or seconds <= 1 then
        return refused == nil
    end
    local payload = command.payload or {}
    payload.due = due_tick or sim.tick() + sim.ticks(seconds)
    command.payload = payload
    local rest = shift.arm(function(step: number): string?
        command.delay_seconds = step
        return sim.timer.schedule(command)
    end, math.max(1, seconds // 2))
    return rest ~= nil
end

-- A late segment subtracts its actual elapsed ticks. Only the final fire
-- reaches the action, even if the operator changes the limit again.
function flight_wakes.waiting(ev: TimerFirePayload, check_trip: boolean?): boolean
    local payload = ev.payload
    local deadline: number? = if payload then payload.due else nil
    if not deadline then
        return false
    end
    if check_trip then
        local _, flight = berths.route_and_flight(ev.scope_entity)
        if not flight or not flight_wakes.matches(ev, flight) then
            return true
        end
        -- A warning that finished late can extend a trip already in flight.
        local landing = flight.land_tick
        if ev.key == flight_wakes.TRIP and flight.at == "transit" and not flight.move_from
            and flight.warned and landing and landing > deadline then
            deadline = landing
        end
    end
    local left = deadline - sim.tick()
    if left <= 0 then
        return false
    end
    flight_wakes.schedule({
        scope = ev.scope_entity or "round",
        id = ev.timer,
        key = ev.key,
        delay_seconds = sim.seconds(left),
        payload = if payload.serial then { serial = payload.serial, launch = payload.launch } else nil,
    }, deadline)
    return true
end

return table.freeze(flight_wakes)
