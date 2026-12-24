-- Trips start at an endpoint. Only a committed move into the middle level
-- starts a flight clock. The second move has independent admission and retries.
local berths = require("@lib/shuttles/berths")
local blast = require("@lib/shuttles/blast")
local cargo = require("@lib/shuttles/cargo")
local crush = require("@lib/shuttles/crush")
local engines = require("@lib/shuttles/engines")
local jolt = require("@lib/shuttles/jolt")
local receipts = require("@lib/shuttles/receipts")
local timings = require("@lib/shuttles/timings")
local warning = require("@lib/shuttles/warning")

type Route = berths.Route
type Flight = berths.Flight

local dispatch = {}
dispatch.TIMER = berths.TIMER
dispatch.NOTICE = "notice"

local function wake(console: Handle, serial: number, delay: number, key: string?): boolean
    return sim.timer.schedule({
        scope = console,
        id = dispatch.TIMER,
        key = key or "trip",
        delay_seconds = delay,
        payload = { serial = serial },
    }) == nil
end

local function save(route: Route, flight: Flight): boolean
    return sim.field.set({ entity = route.ground, key = berths.FIELD, value = flight }) == nil
end

local function advance(route: Route, flight: Flight, phase: string, delay: number?, reason: string?): boolean
    local announce = phase ~= flight.phase and phase == "ready"
    flight.serial += 1
    flight.phase = phase
    flight.reason = reason
    if not save(route, flight) then
        return false
    end
    if delay and not wake(route.ground, flight.serial, delay) then
        flight.phase = "offline"
        save(route, flight)
        return false
    end
    if announce then
        wake(berths.dock(route, flight.target), flight.serial, 0.1, dispatch.NOTICE)
    end
    return true
end

-- The panel shows the destination, and keeps it through a live export.
local function aim(route: Route, flight: Flight, target: number): boolean
    flight.target = target
    local panel = sim.resolve(flight.panel)
    local destination = berths.destination(route, target)
    if not panel or sim.appearance.set_state({ entity = panel, state = destination }) ~= nil then
        advance(route, flight, "offline", nil, nil)
        return false
    end
    return true
end

local function depart(route: Route, flight: Flight, level: number, delay: number): ()
    if aim(route, flight, if level == 0 then 2 else 0) then
        local phase = if flight.turnaround then "turnaround" else "boarding"
        if advance(route, flight, phase, delay, nil) then
            local start = delay - timings.BEGIN_SOUND_SECONDS
            wake(
                berths.dock(route, level),
                flight.serial,
                if start > timings.CUE_SECONDS then start else timings.CUE_SECONDS,
                engines.BEGIN
            )
        end
    end
end

-- Every way into the air passes here, so no ship lands without the full
-- warning. Both clocks start with the same cue and stay in step.
local function fly(route: Route, flight: Flight): ()
    local seconds = sim.maps.track_seconds(berths.track(route, flight.target))
    if not seconds or seconds < timings.LANDING_WARNING_SECONDS then
        advance(route, flight, "offline", nil, nil)
        return
    end
    local clock = timings.CUE_SECONDS + seconds
    if advance(route, flight, "flying", clock, nil) then
        local console = berths.dock(route, flight.target)
        wake(console, flight.serial, clock - timings.LANDING_WARNING_SECONDS, warning.START)
        wake(console, flight.serial, clock - timings.LANDING_BLAST_SECONDS, blast.LANDING)
        -- The people aboard are on another level and hear their own copy.
        local arrival = clock - timings.ARRIVE_SOUND_SECONDS
        wake(console, flight.serial, arrival, engines.ARRIVE)
        local panel = sim.resolve(flight.panel)
        if panel then
            wake(panel, flight.serial, arrival, engines.ARRIVE)
        end
    end
end

local function interlocked(route: Route, flight: Flight, level: number): boolean
    local result = berths.interlock(route, flight, level)
    if result == "clear" then
        return true
    end
    local delay = if result == "switching" then timings.BOLT_SECONDS else 1
    if result == "missing" then
        advance(route, flight, "offline", nil, flight.reason)
    elseif result == "stay" then
        flight.turnaround = false
        if level ~= 1 then
            flight.target = level
        end
        advance(route, flight, "hatches", timings.BOLT_SECONDS, nil)
    elseif flight.serial == 0 then
        wake(route.ground, 0, delay)
    else
        advance(route, flight, if result == "power" then "power" else "hatches", delay, flight.reason)
    end
    return false
end

local function commission(route: Route): ()
    local flight = berths.commission(route)
    if not flight then
        return
    elseif flight.hold and flight.target == 2 then
        local hold = sim.resolve(flight.hold)
        local liters = if hold then cargo.liters(hold) else nil
        if not liters then
            advance(route, flight, "offline", nil, nil)
            return
        end
        flight.remaining = liters
        -- A live map export restores authored tank contents. An outbound
        -- deck that reopens empty can return without a delivery.
        if liters == 0 and flight.phase == "flying" then
            if aim(route, flight, 0) then
                fly(route, flight)
            end
            return
        end
    end
    if flight.phase == "flying" then
        fly(route, flight)
        return
    elseif not flight.hold and not interlocked(route, flight, flight.target) then
        return
    end
    if flight.target == 2 and route.letter ~= "b" then
        if flight.remaining > 0 then
            advance(route, flight, "unloading", timings.STROKE_SECONDS, nil)
        else
            depart(route, flight, 2, timings.FIRST_DEPARTURE_SECONDS[route.letter])
        end
    else
        advance(route, flight, "ready", nil, nil)
    end
end

function dispatch.initialize(ev: EntityInitializeDonePayload): ()
    local at = ev.entity.tile
    if ev.result == "done" and ev.origin == "map" and at and at.z == 0 then
        wake(ev.entity, 0, 0.5)
    end
end

function dispatch.operate(route: Route, flight: Flight, actor: Handle): ()
    local ready = flight.phase == "ready" or flight.phase == "stalled"
    local mind = actor.mind
    local player = if mind then mind.player else nil
    if mind and (ready or flight.phase == "power") then
        flight.sender = if player then player.key else nil
        flight.sender_name = mind.name
    end
    if flight.phase == "power" and not flight.turnaround and berths.level(route, flight) == 1 then
        flight.turnaround = true
        advance(route, flight, "turnaround", timings.BOLT_SECONDS, nil)
        return
    end
    if not ready then
        return
    end
    local level = berths.level(route, flight)
    if not level or level == 1 then
        advance(route, flight, "offline", nil, nil)
    elseif flight.hold then
        advance(route, flight, if level == 0 then "loading" else "unloading", 0.5, nil)
    else
        depart(route, flight, level, timings.IGNITION_SECONDS)
    end
end

local function transfer(route: Route, flight: Flight, hold: Handle, level: number): ()
    local loading = flight.phase == "loading"
    if (loading and level ~= 0) or (not loading and level ~= 2) then
        advance(route, flight, "offline", nil, nil)
        return
    end
    if loading and cargo.full(hold) then
        flight.remaining = cargo.CAPACITY_L
        depart(route, flight, level, timings.IGNITION_SECONDS)
        return
    end
    if not loading and cargo.empty(hold) and flight.remaining <= cargo.EPSILON_L then
        depart(route, flight, level, timings.IGNITION_SECONDS)
        return
    end
    local tank = berths.tank(route, level)
    if tank and cargo.pump(hold, tank, loading, flight.serial) then
        receipts.expect_stroke(route, flight, tank)
    else
        advance(route, flight, "stalled", nil, nil)
    end
end

local function move(route: Route, flight: Flight, level: number, hold: Handle?): ()
    if level == flight.target then
        advance(route, flight, "offline", nil, nil)
        return
    end
    if hold then
        local clear = if flight.target == 0 then cargo.empty(hold) else cargo.full(hold)
        if not clear then
            advance(route, flight, if level == 1 then "offline" else "stalled", nil, nil)
            return
        end
    end
    local at = route.ground.tile
    if not at then
        return
    end
    -- Only a landing is announced, so only a landing may crush. Whatever is in
    -- the way of a launch still holds the ship at its berth.
    local landing = level == 1
    local request = sim.maps.move_region({
        instance = at.instance,
        placement = route.placement,
        target = {
            site = if level ~= 1 then "transit_" .. route.letter else berths.destination(route, flight.target),
        },
        occupants = if landing then crush.OCCUPANTS else "refuse",
        built = if landing then crush.BUILT else "refuse",
        track = if landing then nil else berths.track(route, flight.target),
    })
    receipts.expect_move(route, flight, request)
end

local function refused(route: Route, flight: Flight, reason: string?): ()
    if reason == "stale_instance" or reason == "not_owner" or reason == "unknown_placement"
        or reason == "unknown_site" or reason == "unknown_track" or reason == "bounds" or reason == "facing" or reason == "volume"
    then
        advance(route, flight, "offline", nil, reason)
    else
        advance(route, flight, "blocked", timings.RETRY_SECONDS, reason)
    end
end

-- A refused launch leaves the ship at its origin. Release the passengers
-- there before taking the service offline or scheduling a fresh attempt.
local function park(route: Route, flight: Flight, level: number, reason: string?): ()
    -- Complete the existing approach with the doors locked. A fresh
    -- launch starts the return track only after the deck actually moves.
    if flight.turnaround then
        if reason then
            refused(route, flight, reason)
        else
            depart(route, flight, level, timings.RETRY_SECONDS)
        end
        return
    end
    flight.target = level
    flight.reason = reason
    if not interlocked(route, flight, level) then
        return
    end
    if reason then
        flight.target = 2 - level
        refused(route, flight, reason)
    else
        advance(route, flight, "ready", nil, nil)
    end
end

local function docked(route: Route, flight: Flight, level: number): ()
    blast.landed(berths.dock(route, level))
    if not flight.hold then
        park(route, flight, level, nil)
    elseif level == 2 then
        advance(route, flight, "unloading", timings.STROKE_SECONDS, nil)
    else
        advance(route, flight, "ready", nil, nil)
    end
end

function dispatch.fire(ev: TimerFirePayload): ()
    local ground = ev.scope_entity
    if not ground then
        return
    end
    local route = berths.route(ground)
    if not route or route.ground ~= ground then
        return
    end
    local flight = berths.flight(route)
    if not flight then
        if ev.payload.serial == 0 then
            commission(route)
        end
        return
    end
    if flight.serial ~= ev.payload.serial then
        return
    end
    receipts.clear(ground)
    local move_from = flight.move_from
    flight.move_from = nil
    local level = berths.level(route, flight)
    local hold = if flight.hold then sim.resolve(flight.hold) else nil
    if not level or (flight.hold and not hold) then
        advance(route, flight, "offline", nil, nil)
        return
    end
    -- An unanswered request can still have moved the deck. The backup
    -- timer for a launch spans the entire flight before allowing landing.
    if move_from and level ~= move_from then
        if level == flight.target then
            docked(route, flight, level)
            return
        end
        flight.turnaround = false
        if level == 1 then
            fly(route, flight)
            return
        end
    end
    if not hold then
        if level == flight.target then
            park(route, flight, level, flight.reason)
            return
        elseif level ~= 1 and (move_from or receipts.full()) then
            -- A rejected launch can exhaust the reply budget.
            park(route, flight, level, if move_from then "unanswered" else "limit")
            return
        elseif not interlocked(route, flight, level) then
            return
        end
    end
    local pumping = flight.phase == "loading" or flight.phase == "unloading"
    flight.move_from = if pumping then nil else level
    local launch = not pumping and level ~= 1
    local flying = if launch then sim.maps.track_seconds(berths.track(route, flight.target)) else nil
    local delay = flying or timings.RETRY_SECONDS
    if receipts.full() or not advance(route, flight, flight.phase, delay, nil) then
        advance(route, flight, "offline", nil, nil)
        return
    end
    if hold and pumping then
        transfer(route, flight, hold, level)
    else
        move(route, flight, level, hold)
    end
end

function dispatch.moved(ev: MapsMoveRegionDonePayload): ()
    local route, flight = receipts.moved(ev)
    if not route or not flight then
        return
    end
    flight.move_from = nil
    local level = berths.level(route, flight)
    local panel = sim.resolve(flight.panel)
    if panel and ev.result == "done" then
        wake(panel, flight.serial, timings.CUE_SECONDS, jolt.KEY)
    end
    if ev.result ~= "done" then
        if not flight.hold and level and level ~= 1 and level ~= flight.target then
            park(route, flight, level, ev.reason)
        else
            refused(route, flight, ev.reason)
        end
    elseif level == 1 then
        flight.turnaround = false
        fly(route, flight)
        local origin = berths.dock(route, 2 - flight.target)
        blast.takeoff(origin, route, flight)
        wake(origin, flight.serial, timings.CUE_SECONDS, engines.LAUNCH)
        if panel then
            wake(panel, flight.serial, timings.CUE_SECONDS, engines.LAUNCH)
        end
    elseif not level or level ~= flight.target then
        advance(route, flight, "offline", nil, nil)
    else
        docked(route, flight, level)
    end
end

function dispatch.transferred(ev: MatterTransferDonePayload): ()
    local route, flight, liters = receipts.transferred(ev)
    if not route or not flight or not liters then
        return
    end
    if liters <= 0 then
        advance(route, flight, "stalled", nil, nil)
    else
        if flight.phase == "unloading" then
            flight.remaining -= liters
            flight.delivered += liters
        end
        advance(route, flight, flight.phase, timings.STROKE_SECONDS, nil)
    end
end

return table.freeze(dispatch)
