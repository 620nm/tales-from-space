-- Trips start at an endpoint. A scheduled passenger flight keeps its absolute
-- deadline across both moves. Other flights count from their committed launch.
-- A ship never waits for its doors, and in the air there is one outcome: to land.
local aboard = require("@lib/shuttles/aboard")
local berths = require("@lib/shuttles/berths")
local blast = require("@lib/shuttles/blast")
local call = require("@lib/shuttles/call")
local cargo = require("@lib/shuttles/cargo")
local course = require("@lib/shuttles/course")
local doors = require("@lib/shuttles/doors")
local engines = require("@lib/shuttles/engines")
local flight_wakes = require("@lib/shuttles/flight_wakes")
local jolt = require("@lib/shuttles/jolt")
local keeper = require("@lib/shuttles/keeper")
local landing_move = require("@lib/shuttles/landing_move")
local loose = require("@lib/shuttles/loose")
local passengers = require("@lib/shuttles/passengers")
local receipts = require("@lib/shuttles/receipts")
local research_awards = require("@lib/research/awards")
local ship_maps = require("@lib/shuttles/ship_maps")
local timings = require("@lib/shuttles/timings")
local warning = require("@lib/shuttles/warning")

type Route = berths.Route
type Flight = berths.Flight
type Stop = berths.Stop

local dispatch = {}
dispatch.prepare_shift = passengers.prepare
dispatch.location_changed = passengers.location_changed
dispatch.EMPTY = passengers.EMPTY
dispatch.TIMER = berths.TIMER
dispatch.NOTICE = "notice"
dispatch.DOORS = "doors"
dispatch.GANGWAY = "gangway"
-- People are warned of the landing from here on: it comes, whatever is broken.
dispatch.COMMIT = "commit"
dispatch.SKY = "sky"
dispatch.SHED = "shed"
-- People aboard and beside the ship hear that it leaves.
dispatch.CALL = "call"
dispatch.APPROACH = "approach"
-- A ship on its way home from elsewhere has climbed, and crosses.
dispatch.CROSS = "cross"
-- The phase of a ship somebody steers (helm.luau). Its trip waits meanwhile.
dispatch.HELM = "helm"
-- A scheduled ship whose first trip waits for somebody to see it.
dispatch.EXPECTING = "expecting"
-- A spot refused the ship: the helm is given back, and the crew hear why.
dispatch.BROKE = "broke"
-- A spot is tried again only for what passes in a moment: nobody holds a ship
-- over it.
local SPOT_TRIES = 4
local SPOT_RETRY_SECONDS = 0.25

local function wake(scope: Handle?, serial: number, delay: number, key: string?, launch_tick: number?): boolean
    return scope ~= nil and flight_wakes.schedule({
        scope = scope, id = dispatch.TIMER, key = key or flight_wakes.TRIP,
        delay_seconds = delay, payload = { serial = serial, launch = launch_tick },
    })
end

dispatch.wake = wake

local function save(route: Route, flight: Flight): boolean
    return sim.field.set({ entity = route.ground, key = berths.FIELD, value = flight }) == nil
end

dispatch.save = save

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
        wake(berths.voice(route, flight, flight.target), flight.serial, 0.1, dispatch.NOTICE)
    end
    return true
end

-- The panel shows the berth it is bound for, and keeps it through a live export.
local function steer(route: Route, flight: Flight, target: Stop): ()
    flight.target = target
    flight.warned = false
    local panel = sim.resolve(flight.panel)
    if panel then
        sim.appearance.set_state({ entity = panel, state = berths.destination(route, target) })
    end
end

local function depart(route: Route, flight: Flight, stop: Stop, delay: number): boolean
    steer(route, flight, berths.onward(flight, stop))
    flight.seal_looks = 0
    flight.crushed = {}
    flight.tries = 0
    if not advance(route, flight, "boarding", math.max(sim.seconds(1), delay - timings.SEAL_SECONDS), nil) then
        return false
    end
    -- The trip can carry both deadlines alone. Give exact wakes priority over
    -- cues and later door checks, which can fall on the same tick.
    local launch, landing = flight.launch_tick, flight.land_tick
    if launch then
        wake(route.ground, launch, delay, flight_wakes.LIFTOFF)
    end
    if landing then
        wake(route.ground, landing, passengers.remaining(landing), flight_wakes.TOUCHDOWN)
    end
    local start = math.max(delay - timings.BEGIN_SOUND_SECONDS, timings.CUE_SECONDS)
    wake(berths.voice(route, flight, stop), flight.serial, start, engines.BEGIN)
    wake(route.ground, flight.serial, start, dispatch.CALL, launch or sim.tick() + sim.ticks(delay))
    return true
end

-- Only a completed warning starts the countdown and commits the keeper.
local function countdown(route: Route, flight: Flight, clock: number, pulse: number): ()
    local voice = berths.voice(route, flight, flight.target)
    local soonest = sim.seconds(1)
    keeper.keep(route, flight, true, clock)
    wake(voice, flight.serial, pulse, warning.PULSE)
    wake(route.ground, flight.serial, math.max(soonest, clock - timings.LANDING_BLAST_SECONDS), blast.LANDING)
    -- The people aboard are on another map and hear their own copy.
    local arrival = math.max(soonest, clock - timings.ARRIVE_SOUND_SECONDS)
    wake(voice, flight.serial, arrival, engines.ARRIVE)
    local panel = sim.resolve(flight.panel)
    wake(panel, flight.serial, arrival, engines.ARRIVE)
end

-- With no spare timer slot the admitted trip itself carries the survey.
local function warn_after(route: Route, flight: Flight, delay: number): ()
    if not wake(route.ground, flight.serial, delay, dispatch.COMMIT) then
        wake(route.ground, flight.serial, delay)
    end
end

local function announce(route: Route, flight: Flight, clock: number): ()
    wake(route.ground, flight.serial, 2 * timings.CUE_SECONDS, dispatch.DOORS)
    if flight.warned then
        berths.measure(route, flight)
        countdown(route, flight, clock, sim.seconds(1))
    else
        local until_warned = math.max(sim.seconds(1), clock - timings.LANDING_WARNING_SECONDS)
        keeper.keep(route, flight, false, until_warned)
        warn_after(route, flight, until_warned)
    end
end

-- Runs at the console that keeps the trip, wherever the ship is.
function dispatch.call(ev: TimerFirePayload): ()
    local route, flight = berths.route_and_flight(ev.scope_entity)
    if not route or not flight or flight.serial ~= ev.payload.serial then
        return
    end
    local deck = berths.deck(route, flight)
    -- A boarding timer may cover only the next segment of the wait.
    local launch: number = ev.payload.launch
    local seconds = math.min(timings.BEGIN_SOUND_SECONDS, math.ceil(passengers.remaining(launch)))
    if deck and not call.give(berths.hull(flight), deck, route.placement, true, seconds) then
        wake(route.ground, flight.serial, sim.seconds(1), dispatch.CALL, launch)
    end
end

-- Both surveys must finish together. A live trip can wake early and carry
-- the remaining time itself. Only a spent trip needs another timer here.
local function commit(route: Route, flight: Flight): ()
    if flight.warned or flight.at ~= "transit" or flight.move_from
        or (flight.phase ~= "flying" and flight.descent ~= "down") then
        return
    end
    berths.measure(route, flight)
    if not warning.trip(route, flight, flight.target) then
        warn_after(route, flight, timings.EXPECT_SECONDS)
        return
    end
    local clock = timings.LANDING_WARNING_SECONDS
    if not sim.timer.remaining({ scope = route.ground, id = dispatch.TIMER, key = flight_wakes.TRIP }) then
        wake(route.ground, flight.serial, clock)
    end
    local ticks = sim.ticks(clock)
    local earliest = sim.tick() + ticks
    local landing = flight.land_tick
    flight.land_tick = if landing and landing > earliest then landing else earliest
    if flight.descent == "down" then
        -- The helm holds the ship over the spot. Reach it one tick before
        -- the trip removes the flight map, even after a delayed survey.
        local deck, spot = berths.deck(route, flight), flight.spot
        if deck and spot then
            sim.chart.drive({
                guest = deck.gate.instance,
                seconds = sim.seconds(math.max(1, ticks - 1)),
                height = spot.z - deck.gate.z,
                contact = "pass",
            })
        end
    elseif landing and landing < earliest then
        wake(route.ground, earliest, clock, flight_wakes.TOUCHDOWN)
    end
    flight.warned = true
    save(route, flight)
    countdown(route, flight, clock, timings.MARKING_PULSE_SECONDS)
end

function dispatch.commit(ev: TimerFirePayload): ()
    local route, flight = berths.editable_trip(ev.scope_entity)
    if route and route.ground == ev.scope_entity and flight and flight.serial == ev.payload.serial then
        commit(route, flight)
    end
end

-- Every way into the air passes here, so no ship lands without the full
-- warning. Both clocks start with the same cue and stay in step. A ship in the
-- air already (`home`) flies to the start of its landing first, however far that
-- is, and the landing's clock begins there.
local function fly(route: Route, flight: Flight, reason: string?, home: boolean): ()
    local hull = berths.hull(flight)
    local lies = if home then berths.deck(route, flight) else nil
    local pad = if home then berths.pad(route, flight, flight.target) else nil
    local climb: number?, cross: number? = nil, nil
    if lies and pad then
        climb, cross = course.home_seconds(hull, lies, pad)
    end
    local way = if climb and cross then climb + cross + 2 * timings.CUE_SECONDS else timings.TAKEOFF_SECONDS
    local clock = timings.CUE_SECONDS + way + timings.LANDING_SECONDS
    local landing = flight.land_tick
    if landing then
        clock = passengers.remaining(landing)
        way = clock - timings.LANDING_SECONDS
    end
    flight.launch_tick = nil
    flight.at = "transit"
    flight.tries = 0
    flight.cross_seconds = cross
    if not landing then
        flight.warned = false
    end
    if not advance(route, flight, "flying", clock, reason) then
        return
    end
    berths.link(route, flight)
    if flight.shift_tick and route.letter == "a" and flight.target == "terminal" then
        wake(route.ground, 0, sim.seconds(1), dispatch.GANGWAY)
    end
    local sky = berths.aboard(route, flight)
    if way <= 0 then
        local deck, berth = berths.deck(route, flight), berths.pad(route, flight, flight.target)
        if deck and berth then
            course.approach(deck, berth)
        end
        way = sim.seconds(1)
    elseif lies and pad and climb and cross then
        course.climb(lies, pad, climb)
        wake(route.ground, flight.serial, climb + timings.CUE_SECONDS, dispatch.CROSS)
    elseif sky then
        course.takeoff(sky)
    end
    wake(route.ground, flight.serial, way, dispatch.APPROACH)
    announce(route, flight, clock)
end

-- Takes the beacon away and forgets the spot.
local function leave_spot(route: Route, flight: Flight): ()
    local beacon = berths.voice(route, flight, "spot")
    if beacon then
        sim.entity.despawn({ entity = beacon })
    end
    flight.spot, flight.beacon, flight.home, flight.descent = nil, nil, nil, nil
end

-- Whoever gives an order answers for what the ship does next.
local function credit(flight: Flight, actor: Handle): ()
    local mind = actor.mind
    if mind then
        flight.sender = if mind.player then mind.player.key else nil
        flight.sender_name = mind.name
    end
end

-- Keeps a ship where it hangs, in the hands of whoever steers it. The hatch is
-- kept shut however long that is.
local function hang(route: Route, flight: Flight, reason: string?): boolean
    flight.land_tick = nil
    if not advance(route, flight, dispatch.HELM, nil, reason) then
        return false
    end
    wake(route.ground, flight.serial, timings.CUE_SECONDS, dispatch.DOORS)
    keeper.keep(route, flight, false, timings.RETRY_SECONDS)
    return true
end

-- Makes `pad` the end of this trip, for the pilot who chose it.
function dispatch.bind(route: Route, flight: Flight, pad: berths.Pad, actor: Handle): ()
    credit(flight, actor)
    flight.home = flight.target
    flight.spot = pad
    flight.target = "spot"
    flight.descent = "ease"
    flight.tries = 0
    flight.warned = false
    hang(route, flight, nil)
end

-- The ten seconds over a spot. The trip's own clock orders the landing, whatever
-- becomes of the beacon, the panel or the pilot.
function dispatch.come_down(route: Route, flight: Flight, clock: number): ()
    flight.descent = "down"
    flight.tries = 0
    if advance(route, flight, dispatch.HELM, clock, nil) then
        announce(route, flight, clock)
    end
end

-- The ship is bound for its berth again.
local function forget_spot(route: Route, flight: Flight): ()
    if flight.target == "spot" then
        blast.stop(route, flight, "spot")
        flight.target = flight.home or "apron"
        flight.land_tick = nil
        flight.warned = false
        leave_spot(route, flight)
    end
end

-- The spot will not have the ship. Whoever steers has it again (set_down.luau).
function dispatch.break_off(route: Route, flight: Flight, reason: string?): ()
    local pad = berths.pad(route, flight, "spot")
    if pad then
        warning.unmark(pad, berths.hull(flight))
    end
    forget_spot(route, flight)
    if hang(route, flight, reason) then
        wake(route.ground, flight.serial, timings.CUE_SECONDS, dispatch.BROKE)
    end
end

-- Unlocks a ship that has come to rest. While the gate has no power its doors
-- stay bolted until it returns.
local function park(route: Route, flight: Flight): boolean
    local result = doors.release(doors.leaves(route, flight, { flight.target }))
    if result == "clear" then
        return advance(route, flight, "ready", nil, nil)
    elseif result == "power" then
        return advance(route, flight, "power", timings.DOOR_RETRY_SECONDS, nil)
    end
    return advance(route, flight, "hatches", timings.BOLT_SECONDS, nil)
end

-- Reserve the trip before announcing it or requesting another timer. A
-- round-scoped retry has no actor, so its console gives the opening warning.
local function board_service(route: Route, flight: Flight, anchored: boolean): boolean
    if not wake(route.ground, flight.serial + 1, sim.seconds(1)) then
        return false
    end
    if route.letter == "a" then
        if anchored and not warning.trip(route, flight, "apron") then
            sim.timer.cancel({ scope = route.ground, id = dispatch.TIMER, key = flight_wakes.TRIP })
            return false
        end
        steer(route, flight, "apron")
        if anchored then
            flight.warned = true
            local clock = timings.LANDING_WARNING_SECONDS
            local landing = sim.tick() + sim.ticks(clock)
            flight.land_tick = landing
            wake(route.ground, landing, clock, flight_wakes.TOUCHDOWN)
        end
    else
        flight.staging = true
        steer(route, flight, "terminal")
    end
    return advance(route, flight, "boarding", nil, nil)
end

-- Nil leaves this service on the mode's retry clock with the original spawn.
function dispatch.start_service(placement: string, first_spawn_tick: number, joining: boolean): boolean?
    local instance = sim.join_instance()
    if not instance then
        return false
    end
    local route, flight, surveyed = berths.passenger_service(instance, placement)
    if not route or not flight then
        return if surveyed then false else nil
    end
    flight.shift_tick = first_spawn_tick
    local arrivals = placement == "arrivals"
    if not arrivals and flight.at ~= "apron" then
        if not park(route, flight) then
            return nil
        end
    elseif not board_service(route, flight, joining) then
        return nil
    end
    berths.link(route, flight)
    if not arrivals then
        wake(route.ground, 0, sim.seconds(1), dispatch.SKY)
    end
    return true
end

-- The shift timer wakes this service before each launch. Hatches and engine
-- cues count back from the original clock, including at fractional tick rates.
-- As for start_service, nil retries and false means there is no trip to start.
function dispatch.shift_event(key: string, times: timings.DepartureTimes): boolean?
    local instance = sim.join_instance()
    if not instance then
        return false
    end
    local route, kept, surveyed = berths.serving(instance, "departures")
    if not route or not kept or not kept.shift_tick then
        return if surveyed then false else nil
    end
    local flight = table.clone(kept)
    -- An overdue shift wake can race the initial move to the terminal.
    if flight.staging then
        return nil
    end
    local stop = berths.stop(route, flight)
    local launch: number
    if key == "departures_inbound" and stop == "terminal" and not flight.move_from then
        local landing = kept.shift_tick + sim.ticks(times.dock_seconds)
        flight.land_tick = landing
        launch = landing - sim.ticks(timings.TAKEOFF_SECONDS + timings.LANDING_SECONDS)
    elseif key == "departures_outbound" and (stop == "apron" or (stop == "transit" and flight.target == "apron")) then
        launch = kept.shift_tick + sim.ticks(times.leave_seconds)
    elseif key == "departures_outbound" and stop == "terminal" then
        return nil
    else
        return false
    end
    flight.staging = nil
    flight.launch_tick = launch
    if stop == "transit" or flight.move_from then
        -- A blocked approach starts boarding with this deadline when it docks.
        return save(route, flight) or nil
    end
    return depart(route, flight, stop, passengers.remaining(launch)) or nil
end

-- Asks for the ship's own map until it is there. Asked again each time, so a map
-- that is lost while the ship is at its berth comes back.
local function seek_sky(route: Route, checked: ship_maps.Availability?): ()
    local at = route.ground.tile
    if not at then
        return
    end
    local availability: ship_maps.Availability
    if checked then
        availability = checked
    else
        local _, current = ship_maps.of(route.letter)
        availability = current
    end
    if availability ~= "ready" then
        ship_maps.install(route.letter, at, availability)
        wake(route.ground, 0, timings.SKY_SECONDS, dispatch.SKY)
    end
end

-- What is aboard is looked at here, on the ground, never in the air.
local function docked(route: Route, flight: Flight, stop: Stop): ()
    local pad = berths.pad(route, flight, stop)
    if pad then
        warning.unmark(pad, berths.hull(flight))
    end
    flight.at = stop
    flight.target = stop
    berths.learn(route, flight, stop)
    berths.link(route, flight)
    blast.stop(route, flight, stop)
    if flight.shift_tick and route.letter == "a" and stop == "apron" then
        -- Keep this map ready for the empty return.
        passengers.check(route.ground)
    elseif not flight.staging and not flight.launch_tick then
        wake(route.ground, 0, timings.SHED_SECONDS, dispatch.SHED)
    end
    flight.staging = nil
    if stop ~= "spot" then
        leave_spot(route, flight)
    end
    if flight.launch_tick and route.letter == "b" and stop == "apron" then
        local delay = passengers.remaining(flight.launch_tick)
        if delay > timings.SEAL_SECONDS then
            doors.release(doors.leaves(route, flight, { stop }))
        end
        depart(route, flight, stop, delay)
    elseif not flight.hold then
        park(route, flight)
    elseif stop == "terminal" then
        advance(route, flight, "unloading", timings.STROKE_SECONDS, nil)
    else
        advance(route, flight, "ready", nil, nil)
    end
end

-- The map the ship came down from goes, and the next one is asked for.
function dispatch.shed(ev: TimerFirePayload): ()
    local route, flight = berths.route_and_flight(ev.scope_entity)
    if route and flight and flight.at ~= "transit" then
        ship_maps.retire(route.letter)
        wake(route.ground, 0, timings.SKY_SECONDS, dispatch.SKY)
    end
end

function dispatch.sky(ev: TimerFirePayload): ()
    local route = if ev.scope_entity then berths.route(ev.scope_entity) else nil
    if route then
        seek_sky(route)
    end
end

local function anybody_in(): boolean
    for _, mind in sim.query.minds({ current = true }) do
        local player = mind.player
        if player and player.body then
            return true
        end
    end
    return false
end

-- The clock of the first trip starts with the first person in the round, so
-- whoever starts a server and joins it later has not missed the landing.
local function first_trip(route: Route, flight: Flight): ()
    if anybody_in() then
        depart(route, flight, "terminal", timings.FIRST_DEPARTURE_SECONDS[route.letter])
    else
        advance(route, flight, dispatch.EXPECTING, timings.EXPECT_SECONDS, nil)
    end
end

local function commission(route: Route): ()
    seek_sky(route)
    local flight, surveyed = berths.commission(route)
    if not surveyed then
        wake(route.ground, 0, timings.EXPECT_SECONDS)
        return
    elseif not flight then
        return
    end
    route.upper = if flight.upper then sim.resolve(flight.upper) else nil
    berths.link(route, flight)
    local hold = if flight.hold then sim.resolve(flight.hold) else nil
    if passengers.scheduled(route) then
        park(route, flight)
    elseif flight.target == "terminal" and route.letter ~= "b" then
        if hold and not cargo.transfer_complete(cargo.liters(hold), false) then
            advance(route, flight, "unloading", timings.STROKE_SECONDS, nil)
        else
            doors.release(doors.leaves(route, flight, { "terminal" }))
            first_trip(route, flight)
        end
    elseif hold then
        advance(route, flight, "ready", nil, nil)
    else
        park(route, flight)
    end
end

function dispatch.initialize(ev: EntityInitializeDonePayload): ()
    if ev.result == "done" and ev.origin == "map" and berths.keeps_trip(ev.entity) then
        wake(ev.entity, 0, 0.5)
    end
end

-- The ship is in the air already, so its other berth is one more approach away.
local function divert(route: Route, flight: Flight): ()
    local pad = berths.pad(route, flight, flight.target)
    if pad then
        warning.unmark(pad, berths.hull(flight))
    end
    blast.stop(route, flight, flight.target)
    flight.land_tick = nil
    steer(route, flight, berths.onward(flight, flight.target))
    fly(route, flight, "diverted", true)
end

-- Lends a ship on its way to somebody at its helm. The clocks of the trip lapse
-- by their serial, and it keeps its destination.
function dispatch.borrow(route: Route, flight: Flight, actor: Handle): boolean
    -- A landing already ordered is still answered, so it is too late then.
    if passengers.scheduled(route) or berths.stop(route, flight) ~= "transit" or flight.phase ~= "flying" or flight.move_from then
        return false
    end
    credit(flight, actor)
    blast.stop(route, flight, flight.target)
    return hang(route, flight, nil)
end

-- Takes the trip up again from wherever the ship is, with the full warning.
function dispatch.give_back(route: Route, flight: Flight): ()
    forget_spot(route, flight)
    fly(route, flight, nil, true)
end

-- `berth` is the berth whose console was used, if one was. A ship at a spot comes
-- to whichever berth calls it.
function dispatch.operate(route: Route, flight: Flight, actor: Handle, berth: Stop?): ()
    if passengers.scheduled(route) then
        return
    end
    local phase = flight.phase
    local stop = berths.stop(route, flight)
    local refused = stop == "transit" and (phase == "blocked" or phase == "offline")
    -- An "offline" trip has lost its timer, and only an order starts another.
    local waits = phase == "ready" or phase == "stalled" or phase == "power" or phase == "offline"
    if not refused and (stop == "transit" or not waits) then
        return
    end
    credit(flight, actor)
    if refused then
        divert(route, flight)
    elseif stop == "spot" then
        flight.home = berth or flight.home
        depart(route, flight, stop, timings.IGNITION_SECONDS)
    elseif flight.hold then
        advance(route, flight, if stop == "apron" then "loading" else "unloading", 0.5, nil)
    else
        depart(route, flight, stop, timings.IGNITION_SECONDS)
    end
end

local function transfer(route: Route, flight: Flight, stop: Stop): ()
    local hold = if flight.hold then sim.resolve(flight.hold) else nil
    local loading = flight.phase == "loading"
    if not hold or loading ~= (stop == "apron") then
        advance(route, flight, "stalled", nil, nil)
        return
    end
    local hold_liters = cargo.liters(hold)
    if cargo.transfer_complete(hold_liters, loading) then
        depart(route, flight, stop, timings.IGNITION_SECONDS)
        return
    end
    -- Retry an unfinished survey without issuing a stroke or waiting for a receipt.
    local tank, surveyed = berths.tank(route, flight, stop)
    if not surveyed then
        advance(route, flight, flight.phase, timings.RETRY_SECONDS, nil)
    elseif
        tank
        and advance(route, flight, flight.phase, timings.RETRY_SECONDS, nil)
        and cargo.pump(hold, tank, loading, flight.serial, hold_liters)
    then
        receipts.expect_stroke(route, flight, tank)
    else
        advance(route, flight, "stalled", nil, nil)
    end
end

-- Asks for one move. The timer asks again if no answer comes.
local function move(route: Route, flight: Flight, stop: Stop, sky: MapInstance?): ()
    local at = route.ground.tile
    local instance = berths.aboard(route, flight)
    if not at or not instance then
        return
    end
    local landing = stop == "transit"
    if landing then
        flight.land_tick = nil
    end
    if not landing and not sky and not flight.staging then
        advance(route, flight, "no_sky", timings.SKY_SECONDS, nil)
        seek_sky(route)
        return
    end
    local spot = if landing and flight.target == "spot" then berths.pad(route, flight, "spot") else nil
    flight.move_from = stop
    advance(route, flight, flight.phase, timings.RETRY_SECONDS, flight.reason)
    -- An opening descent starts aloft. Following the old berth would show a
    -- takeoff there and a jump to the start of the landing path.
    local chart: RegionChart = if flight.land_tick and route.letter == "a" then "keep" else "follow"
    local request = if flight.staging
        then landing_move.reposition(instance, route.placement, berths.destination(route, flight.target))
        elseif spot then landing_move.to_spot(instance, route.placement, spot.gate, berths.turns(spot))
        elseif landing or not sky then landing_move.to_site(instance, route.placement, at.instance, berths.destination(route, flight.target))
        else landing_move.to_site(instance, route.placement, sky, ship_maps.SITE, berths.ends(route.letter, at.instance), chart)
    receipts.expect_move(route, flight, request, berths.deck(route, flight))
end

-- Check the actual deck again at the instant of departure. The last person
-- stepping off can still be standing in the station door.
function dispatch.empty(ev: TimerFirePayload): ()
    local route, flight = berths.editable_trip(ev.scope_entity)
    if not route or not flight or not flight.shift_tick or route.letter ~= "a"
        or flight.at ~= "apron" or flight.target ~= "apron" or flight.move_from then
        return
    end
    local sky, availability = ship_maps.of(route.letter)
    local empty, rider = passengers.empty(route, flight)
    if not sky or not empty then
        if not sky then
            seek_sky(route, availability)
        end
        passengers.wait(route.ground, rider)
        return
    end
    passengers.clear()
    steer(route, flight, "terminal")
    flight.crushed = {}
    doors.secure(doors.leaves(route, flight, {}))
    move(route, flight, "apron", sky)
end

local function spot_refused(route: Route, flight: Flight, ev: MapsMoveRegionDonePayload): ()
    local reason: string = if ev.reason then ev.reason else "unanswered"
    if berths.PASSING[reason] and flight.tries < SPOT_TRIES then
        flight.tries += 1
        advance(route, flight, flight.phase, SPOT_RETRY_SECONDS, reason)
        return
    end
    dispatch.break_off(route, flight, landing_move.in_the_way(ev.blockers))
end

-- At its berth a ship lets the people out between tries, and never gives up. In
-- the air it goes to the other berth when this one will not have it.
local function refused(route: Route, flight: Flight, stop: Stop, reason: string): ()
    if stop == "transit" then
        flight.tries += 1
        local lies, pad = berths.deck(route, flight), berths.pad(route, flight, flight.target)
        if lies and pad then
            course.hover(lies, pad)
        end
        local limit = if berths.PASSING[reason] then timings.PATIENT_LANDING_TRIES else timings.LANDING_TRIES
        if flight.tries >= limit then
            divert(route, flight)
        else
            flight.land_tick = sim.tick() + sim.ticks(timings.RETRY_SECONDS)
            advance(route, flight, "blocked", timings.RETRY_SECONDS, reason)
        end
        return
    end
    if flight.shift_tick and route.letter == "a" and stop == "apron" and flight.target == "terminal" then
        steer(route, flight, stop)
        passengers.wait(route.ground)
        park(route, flight)
        return
    end
    doors.release(doors.leaves(route, flight, { stop }))
    advance(route, flight, "blocked", timings.RETRY_SECONDS, reason)
end

function dispatch.cross(ev: TimerFirePayload): ()
    local ground = ev.scope_entity
    local route, flight = berths.route_and_flight(ground)
    if not route or not flight or flight.serial ~= ev.payload.serial then
        return
    end
    local lies, pad = berths.deck(route, flight), berths.pad(route, flight, flight.target)
    if lies and pad and berths.stop(route, flight) == "transit" then
        course.cross(berths.hull(flight), lies, pad, flight.cross_seconds or 0)
    end
end

-- The second leg of a flight. The berth may have changed since the first.
function dispatch.approach(ev: TimerFirePayload): ()
    local ground = ev.scope_entity
    local route, flight = berths.route_and_flight(ground)
    if not route or not flight or flight.serial ~= ev.payload.serial then
        return
    end
    local lies, pad = berths.deck(route, flight), berths.pad(route, flight, flight.target)
    if lies and pad and berths.stop(route, flight) == "transit" then
        if flight.land_tick then
            local left = passengers.remaining(flight.land_tick)
            if route.letter ~= "a" then
                course.approach(lies, pad)
                -- B may have missed its approach while still staging. Its
                -- warning starts here at the earliest, even past its dock time.
                left = math.max(left, timings.LANDING_WARNING_SECONDS)
            end
            course.descend(lies, left)
        else
            course.landing(lies, pad)
        end
    end
end

-- Shuts the doors in the last moments of boarding, on whoever stands in them,
-- and leaves on time. Without a map to fly on nothing is shut, so people come
-- and go until there is one.
local function launch(route: Route, flight: Flight, stop: Stop): ()
    if flight.staging then
        doors.secure(doors.leaves(route, flight, { stop }))
        move(route, flight, stop, nil)
        return
    end
    local arriving = route.letter == "a" and flight.land_tick ~= nil
    local sky, availability = ship_maps.of(route.letter)
    if not sky then
        flight.seal_looks = 0
        advance(route, flight, "no_sky", timings.SKY_SECONDS, nil)
        seek_sky(route, availability)
        return
    end
    local launch_tick = flight.launch_tick
    if arriving or (launch_tick and sim.tick() >= launch_tick) then
        doors.secure(doors.leaves(route, flight, { stop }))
        flight.seal_looks = 0
        move(route, flight, stop, sky)
        return
    end
    local look = flight.seal_looks + 1
    local wait = timings.SEAL_LOOKS[look]
    if launch_tick then
        local left = passengers.remaining(launch_tick)
        wait = if wait and wait < left then wait else left
    end
    if not wait then
        flight.seal_looks = 0
        move(route, flight, stop, sky)
        return
    end
    local leaves = doors.leaves(route, flight, { stop })
    if doors.sweep(leaves, flight) == nil then
        advance(route, flight, "hatches", wait, nil)
        return
    end
    flight.seal_looks = look
    doors.secure(leaves)
    advance(route, flight, "hatches", wait, nil)
end

function dispatch.fire(ev: TimerFirePayload): ()
    local ground = ev.scope_entity
    local route, flight = berths.editable_trip(ground)
    if not route or route.ground ~= ground then
        return
    end
    if not flight then
        if ev.payload.serial == 0 then
            commission(route)
        end
        return
    end
    if not flight_wakes.matches(ev, flight) then
        return
    end
    -- An early touchdown segment can run before launch. Check position
    -- only when the whole wait ends.
    if ev.key == flight_wakes.LIFTOFF or ev.key == flight_wakes.TOUCHDOWN then
        if flight.move_from or (ev.key == flight_wakes.TOUCHDOWN) ~= (flight.at == "transit") then
            return
        end
    end
    if flight.phase == dispatch.EXPECTING then
        first_trip(route, flight)
        return
    elseif flight.phase == "boarding" and flight.shift_tick and route.letter == "a"
        and flight.target == "apron" and not flight.warned then
        if not board_service(route, flight, true) then
            wake(ground, ev.payload.serial, timings.EXPECT_SECONDS)
        end
        return
    end
    receipts.clear(route.ground)
    local move_from = flight.move_from
    flight.move_from = nil
    local stop = berths.stop(route, flight)
    if move_from and stop ~= move_from then
        -- An unanswered request moved the ship after all.
        if stop == "transit" then
            fly(route, flight, nil, false)
        else
            docked(route, flight, stop)
        end
    elseif move_from and stop == "transit" and flight.target == "spot" then
        dispatch.break_off(route, flight, "other")
    elseif move_from then
        refused(route, flight, stop, "unanswered")
    elseif stop == "transit" then
        if not flight.warned then
            commit(route, flight)
        elseif flight.land_tick and sim.tick() < flight.land_tick then
            wake(ground, flight.serial, passengers.remaining(flight.land_tick))
        else
            move(route, flight, stop, nil)
        end
    elseif flight.phase == "loading" or flight.phase == "unloading" then
        transfer(route, flight, stop)
    elseif stop == flight.target and not flight.land_tick then
        park(route, flight)
    else
        local hold = if flight.hold then sim.resolve(flight.hold) else nil
        local ready = not hold or stop == "spot" or cargo.transfer_complete(cargo.liters(hold), stop == "apron")
        if ready then
            launch(route, flight, stop)
        else
            advance(route, flight, if stop == "apron" then "loading" else "unloading", timings.STROKE_SECONDS, nil)
        end
    end
end

-- This door can still be occupied after the return flight has landed. Its
-- timer follows the berth independently of the ship's trip serial.
function dispatch.gangway(ev: TimerFirePayload): ()
    local route, flight = berths.route_and_flight(ev.scope_entity)
    if route and flight and flight.shift_tick and route.letter == "a" and flight.target == "terminal" then
        local wait = doors.after_exit(route, flight)
        if wait then
            wake(route.ground, 0, wait, dispatch.GANGWAY)
        end
    end
end

-- The empty return leaves the apron door to its own timer.
function dispatch.doors(ev: TimerFirePayload): ()
    local ground = ev.scope_entity
    local route, flight = berths.editable_trip(ground)
    if not route or not flight or flight.serial ~= ev.payload.serial or berths.stop(route, flight) ~= "transit" then
        return
    end
    local exiting = flight.shift_tick and route.letter == "a" and flight.target == "terminal"
    local leaves = if exiting then doors.leaves(route, flight, { "terminal" })
        else doors.leaves(route, flight, { "apron", "terminal", "spot" })
    local swept = doors.sweep(leaves, flight)
    if swept == nil then
        wake(route.ground, flight.serial, timings.DOOR_RETRY_SECONDS, dispatch.DOORS)
        return
    elseif swept then
        save(route, flight)
    end
    local wait = doors.secure(leaves)
    if wait then
        wake(route.ground, flight.serial, wait, dispatch.DOORS)
    end
end

function dispatch.moved(ev: MapsMoveRegionDonePayload): ()
    loose.moved(ev)
    local route, flight, lay = receipts.moved(ev)
    if not route or not flight then
        return
    end
    local from = flight.move_from or flight.at
    flight.move_from = nil
    if ev.result ~= "done" and from == "transit" and flight.target == "spot" then
        spot_refused(route, flight, ev)
        return
    elseif ev.result ~= "done" then
        refused(route, flight, from, ev.reason or "unanswered")
        return
    end
    local deck = berths.deck(route, flight)
    if lay and deck then
        aboard.carry(berths.hull(flight), lay, deck)
    end
    local panel = sim.resolve(flight.panel)
    if flight.staging then
        docked(route, flight, flight.target)
        return
    elseif from == "transit" then
        docked(route, flight, flight.target)
        wake(panel, flight.serial, timings.CUE_SECONDS, jolt.KEY)
        return
    end
    fly(route, flight, nil, false)
    if route.letter == "a" and flight.shift_tick and flight.target == "apron" then
        return
    end
    wake(panel, flight.serial, timings.CUE_SECONDS, jolt.KEY)
    local origin = berths.voice(route, flight, from)
    blast.takeoff(route, flight, from)
    wake(origin, flight.serial, timings.CUE_SECONDS, engines.LAUNCH)
    wake(panel, flight.serial, timings.CUE_SECONDS, engines.LAUNCH)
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
            flight.delivered += liters
            local upper = route.upper
            local site = (if upper ~= nil and upper.alive then upper.tile else nil)
                or (if route.ground.alive then route.ground.tile else nil)
            research_awards.record_progress("sup_tanker_unload", liters, {
                site = site,
                target_key = "route:" .. route.letter,
            })
        end
        advance(route, flight, flight.phase, timings.STROKE_SECONDS, nil)
    end
end

return table.freeze(dispatch)
