-- Trips start at an endpoint. Only a committed move onto the ship's own
-- map starts a flight clock. The second move has independent admission and retries.
-- A ship never waits for its doors, and in the air there is one outcome: to land.
local aboard = require("@lib/shuttles/aboard")
local berths = require("@lib/shuttles/berths")
local blast = require("@lib/shuttles/blast")
local cargo = require("@lib/shuttles/cargo")
local course = require("@lib/shuttles/course")
local crush = require("@lib/shuttles/crush")
local doors = require("@lib/shuttles/doors")
local engines = require("@lib/shuttles/engines")
local jolt = require("@lib/shuttles/jolt")
local loose = require("@lib/shuttles/loose")
local receipts = require("@lib/shuttles/receipts")
local ship_maps = require("@lib/shuttles/ship_maps")
local timings = require("@lib/shuttles/timings")
local warning = require("@lib/shuttles/warning")

type Route = berths.Route
type Flight = berths.Flight
type Stop = berths.Stop

local dispatch = {}
dispatch.TIMER = berths.TIMER
dispatch.NOTICE = "notice"
dispatch.DOORS = "doors"
dispatch.RESCUE = "rescue"
dispatch.SKY = "sky"
dispatch.APPROACH = "approach"
-- A ship on its way home from elsewhere has climbed, and crosses.
dispatch.CROSS = "cross"
-- The phase of a ship somebody steers (helm.luau). Its trip waits meanwhile.
dispatch.HELM = "helm"
-- A spot refused the ship: the helm is given back, and the crew hear why.
dispatch.BROKE = "broke"
-- Refusals that end by themselves. `occupied` and `limit` are not:
-- people, loose things and buildings make way (crush.luau), so what is left stays.
local PASSING: { [string]: boolean } = {
    not_ready = true,
    stale_placement = true,
    stale_plan = true,
    reserved = true,
    active_work = true,
    command_depth = true,
}
table.freeze(PASSING)
-- A spot is tried again only for what passes in a moment: nobody holds a ship
-- over it.
local SPOT_TRIES = 4
local SPOT_RETRY_SECONDS = 0.25
-- How many things in the way the engine names (docs/luau-api/maps-move-region.md).
local BLOCKERS_TOLD = 16

local function wake(scope: Handle?, serial: number, delay: number, key: string?): boolean
    return scope ~= nil and sim.timer.schedule({
        scope = scope,
        id = dispatch.TIMER,
        key = key or "trip",
        delay_seconds = delay,
        payload = { serial = serial },
    }) == nil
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
    flight.warned, flight.clearing = false, false
    local panel = sim.resolve(flight.panel)
    if panel then
        sim.appearance.set_state({ entity = panel, state = berths.destination(route, target) })
    end
end

local function depart(route: Route, flight: Flight, stop: Stop, delay: number): ()
    steer(route, flight, berths.onward(flight, stop))
    flight.seal_looks = 0
    flight.crushed = {}
    flight.tries = 0
    if advance(route, flight, "boarding", delay - timings.SEAL_SECONDS, nil) then
        local start = delay - timings.BEGIN_SOUND_SECONDS
        wake(
            berths.voice(route, flight, stop),
            flight.serial,
            if start > timings.CUE_SECONDS then start else timings.CUE_SECONDS,
            engines.BEGIN
        )
    end
end

-- What is heard, seen and felt before a landing `clock` seconds from now, the same
-- at a berth and at a spot. No ship lands without the full warning.
local function announce(route: Route, flight: Flight, clock: number): ()
    local voice = berths.voice(route, flight, flight.target)
    wake(voice, flight.serial, clock - timings.LANDING_WARNING_SECONDS, warning.START)
    wake(route.ground, flight.serial, clock - timings.LANDING_BLAST_SECONDS, blast.LANDING)
    -- The people aboard are on another map and hear their own copy.
    local arrival = clock - timings.ARRIVE_SOUND_SECONDS
    wake(voice, flight.serial, arrival, engines.ARRIVE)
    wake(route.ground, flight.serial, 2 * timings.CUE_SECONDS, dispatch.DOORS)
    local panel = sim.resolve(flight.panel)
    wake(panel, flight.serial, arrival, engines.ARRIVE)
    wake(panel, flight.serial, clock + timings.RETRY_SECONDS, dispatch.RESCUE)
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
    flight.at = "transit"
    flight.tries = 0
    flight.cross_seconds = cross
    flight.warned = false
    if not advance(route, flight, "flying", clock, reason) then
        return
    end
    berths.link(route, flight, true)
    local sky = berths.aboard(route, flight)
    if lies and pad and climb and cross then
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
    if not advance(route, flight, dispatch.HELM, nil, reason) then
        return false
    end
    wake(route.ground, flight.serial, timings.CUE_SECONDS, dispatch.DOORS)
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
    flight.warned, flight.clearing = false, false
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
        flight.warned, flight.clearing = false, false
        leave_spot(route, flight)
    end
end

-- The spot will not have the ship. Whoever steers has it again (set_down.luau).
function dispatch.break_off(route: Route, flight: Flight, reason: string?): ()
    forget_spot(route, flight)
    if hang(route, flight, reason) then
        wake(route.ground, flight.serial, timings.CUE_SECONDS, dispatch.BROKE)
    end
end

-- Unlocks a ship that has come to rest. While the gate has no power its doors
-- stay bolted, and they open when it returns.
local function park(route: Route, flight: Flight): ()
    local result = doors.release(doors.leaves(route, flight, { flight.target }))
    if result == "clear" then
        advance(route, flight, "ready", nil, nil)
    elseif result == "power" then
        advance(route, flight, "power", timings.DOOR_RETRY_SECONDS, nil)
    else
        advance(route, flight, "hatches", timings.BOLT_SECONDS, nil)
    end
end

-- Asks for the ship's own map until it is there. Asked again each time, so a map
-- that is lost while the ship is at its berth comes back.
local function seek_sky(route: Route): ()
    local at = route.ground.tile
    if at and not ship_maps.of(route.letter) then
        ship_maps.install(route.letter, at)
        wake(route.ground, 0, timings.SKY_SECONDS, dispatch.SKY)
    end
end

-- What is aboard is looked at here, on the ground, never in the air.
local function docked(route: Route, flight: Flight, stop: Stop): ()
    flight.at = stop
    flight.target = stop
    berths.learn(route, flight, stop)
    berths.link(route, flight, false)
    blast.stop(route, flight, stop)
    ship_maps.retire(route.letter)
    wake(route.ground, 0, timings.SKY_SECONDS, dispatch.SKY)
    if stop ~= "spot" then
        leave_spot(route, flight)
    end
    if not flight.hold then
        park(route, flight)
    elseif stop == "terminal" then
        advance(route, flight, "unloading", timings.STROKE_SECONDS, nil)
    else
        advance(route, flight, "ready", nil, nil)
    end
end

function dispatch.sky(ev: TimerFirePayload): ()
    local route = if ev.scope_entity then berths.route(ev.scope_entity) else nil
    if route then
        seek_sky(route)
    end
end

local function commission(route: Route): ()
    seek_sky(route)
    local flight = berths.commission(route)
    if not flight then
        return
    end
    route.upper = if flight.upper then sim.resolve(flight.upper) else nil
    berths.link(route, flight, false)
    local hold = if flight.hold then sim.resolve(flight.hold) else nil
    local empty = hold ~= nil and cargo.empty(hold)
    if flight.target == "terminal" and route.letter ~= "b" then
        if hold and not empty then
            advance(route, flight, "unloading", timings.STROKE_SECONDS, nil)
        else
            doors.release(doors.leaves(route, flight, { "terminal" }))
            depart(route, flight, "terminal", timings.FIRST_DEPARTURE_SECONDS[route.letter])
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
    blast.stop(route, flight, flight.target)
    steer(route, flight, berths.onward(flight, flight.target))
    fly(route, flight, "diverted", true)
end

-- Lends a ship on its way to somebody at its helm. The clocks of the trip lapse
-- by their serial, and it keeps its destination.
function dispatch.borrow(route: Route, flight: Flight, actor: Handle): boolean
    -- A landing already ordered is still answered, so it is too late then.
    if berths.stop(route, flight) ~= "transit" or flight.phase ~= "flying" or flight.move_from then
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
    if (loading and cargo.full(hold)) or (not loading and cargo.empty(hold)) then
        depart(route, flight, stop, timings.IGNITION_SECONDS)
        return
    end
    -- An unanswered stroke is asked for again.
    local tank = berths.tank(route, flight, stop)
    if
        tank
        and advance(route, flight, flight.phase, timings.RETRY_SECONDS, nil)
        and cargo.pump(hold, tank, loading, flight.serial)
    then
        receipts.expect_stroke(route, flight, tank)
    else
        advance(route, flight, "stalled", nil, nil)
    end
end

-- Asks for one move, up or down. The timer asks again if no answer comes.
local function move(route: Route, flight: Flight, stop: Stop): ()
    local at = route.ground.tile
    local instance = berths.aboard(route, flight)
    if not at or not instance then
        return
    end
    local landing = stop == "transit"
    local sky = ship_maps.of(route.letter)
    if not landing and not sky then
        seek_sky(route)
        advance(route, flight, "no_sky", timings.SKY_SECONDS, nil)
        return
    end
    -- At a spot only what may be cleared goes: the first order clears nothing
    -- that is built, and its answer says what is there (`cleared`).
    local spot = if landing and flight.target == "spot" then berths.pad(route, flight, "spot") else nil
    flight.move_from = stop
    advance(route, flight, flight.phase, timings.RETRY_SECONDS, flight.reason)
    local request = sim.maps.move_region({
        instance = instance,
        placement = route.placement,
        target = if spot
            then { at = spot.gate, turns = berths.turns(spot) }
            else {
                map = if landing then at.instance else sky,
                site = if landing then berths.destination(route, flight.target) else ship_maps.site(flight.ship),
            },
        -- A launch pushes aside what is in its way too, but kills nobody
        -- (crush.luau): it is not announced to whoever is up there.
        occupants = crush.OCCUPANTS,
        built = if spot and not flight.clearing then "refuse" else crush.BUILT,
        -- Nothing plugged in or linked across the hull holds it at either end.
        connections = "cut",
        -- The ship is over the berth it left, or no longer over the one it is on,
        -- in the tick it moves.
        chart = "follow",
    })
    receipts.expect_move(route, flight, request, berths.deck(route, flight))
end

-- What kept a ship from a spot. The station's walls and floors stay, and so do the
-- map's own ground and other ships. A full list may hide one of them.
local function in_the_way(blockers: { RegionMoveBlocker }): string?
    local kinds: { [string]: boolean } = {}
    for _, blocker in blockers do
        kinds[blocker.class] = true
    end
    if kinds.region then
        return "ship"
    elseif kinds.ground then
        return "ground"
    elseif kinds.turf or #blockers >= BLOCKERS_TOLD then
        return "built"
    end
    return if #blockers == 0 then "other" else nil
end

local function spot_refused(route: Route, flight: Flight, ev: MapsMoveRegionDonePayload): ()
    local reason: string = if ev.reason then ev.reason else "unanswered"
    if PASSING[reason] and flight.tries < SPOT_TRIES then
        flight.tries += 1
        advance(route, flight, flight.phase, SPOT_RETRY_SECONDS, reason)
        return
    end
    local why = in_the_way(ev.blockers)
    if not why and not flight.clearing then
        flight.clearing = true
        move(route, flight, "transit")
        return
    end
    dispatch.break_off(route, flight, why or "other")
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
        local limit = if PASSING[reason] then timings.PATIENT_LANDING_TRIES else timings.LANDING_TRIES
        if flight.tries >= limit then
            divert(route, flight)
        else
            advance(route, flight, "blocked", timings.RETRY_SECONDS, reason)
        end
        return
    end
    doors.release(doors.leaves(route, flight, { stop }))
    advance(route, flight, "blocked", timings.RETRY_SECONDS, reason)
end

function dispatch.cross(ev: TimerFirePayload): ()
    local ground = ev.scope_entity
    local route = if ground then berths.route(ground) else nil
    local flight = if route then berths.flight(route) else nil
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
    local route = if ground then berths.route(ground) else nil
    local flight = if route then berths.flight(route) else nil
    if not route or not flight or flight.serial ~= ev.payload.serial then
        return
    end
    local lies, pad = berths.deck(route, flight), berths.pad(route, flight, flight.target)
    if lies and pad and berths.stop(route, flight) == "transit" then
        course.landing(lies, pad)
    end
end

-- Shuts the doors in the last moments of boarding, on whoever stands in them,
-- and leaves on time. Without a map to fly on nothing is shut, so people come
-- and go until there is one.
local function launch(route: Route, flight: Flight, stop: Stop): ()
    if not ship_maps.of(route.letter) then
        flight.seal_looks = 0
        seek_sky(route)
        advance(route, flight, "no_sky", timings.SKY_SECONDS, nil)
        return
    end
    local look = flight.seal_looks + 1
    local wait = timings.SEAL_LOOKS[look]
    if not wait then
        flight.seal_looks = 0
        move(route, flight, stop)
        return
    end
    flight.seal_looks = look
    local leaves = doors.leaves(route, flight, { stop })
    doors.sweep(leaves, flight)
    doors.secure(leaves)
    advance(route, flight, "hatches", wait, nil)
end

function dispatch.fire(ev: TimerFirePayload): ()
    local ground = ev.scope_entity
    local route = if ground then berths.route(ground) else nil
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
        move(route, flight, stop)
    elseif flight.phase == "loading" or flight.phase == "unloading" then
        transfer(route, flight, stop)
    elseif stop == flight.target then
        park(route, flight)
    else
        local hold = if flight.hold then sim.resolve(flight.hold) else nil
        local ready = not hold or stop == "spot" or (if stop == "apron" then cargo.full(hold) else cargo.empty(hold))
        if ready then
            launch(route, flight, stop)
        else
            advance(route, flight, if stop == "apron" then "loading" else "unloading", timings.STROKE_SECONDS, nil)
        end
    end
end

-- In the air the hatch and both gangways are kept shut, on whoever it was that
-- held them at the launch.
function dispatch.doors(ev: TimerFirePayload): ()
    local ground = ev.scope_entity
    local route = if ground then berths.route(ground) else nil
    local flight = if route then berths.flight(route) else nil
    if not route or not flight or flight.serial ~= ev.payload.serial or berths.stop(route, flight) ~= "transit" then
        return
    end
    local leaves = doors.leaves(route, flight, { "apron", "terminal", "spot" })
    if doors.sweep(leaves, flight) then
        save(route, flight)
    end
    local wait = doors.secure(leaves)
    if wait then
        wake(route.ground, flight.serial, wait, dispatch.DOORS)
    end
end

-- The trip is kept at the ground console. Should that be gone, the ship's own
-- panel still knows its destination, and brings it down.
function dispatch.rescue(ev: TimerFirePayload): ()
    local panel = ev.scope_entity
    local at = if panel then panel.tile else nil
    if not panel or not at or not berths.aloft(panel) then
        return
    end
    local site = panel.state
    local placement = if site then berths.placement(site) else nil
    if site and placement and not berths.route(panel) then
        local request = sim.maps.move_region({
            instance = at.instance,
            placement = placement,
            target = { map = berths.home(site), site = site },
            occupants = crush.OCCUPANTS,
            built = crush.BUILT,
            connections = "cut",
            chart = "follow",
        })
        receipts.expect_rescue(panel, request)
    end
    wake(panel, ev.payload.serial, timings.RETRY_SECONDS, dispatch.RESCUE)
end

function dispatch.moved(ev: MapsMoveRegionDonePayload): ()
    loose.moved(ev)
    local rescued = receipts.rescued(ev)
    if rescued then
        if ev.result == "done" then
            blast.down(rescued)
            berths.set_down(rescued)
        end
        return
    end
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
    if from == "transit" then
        docked(route, flight, flight.target)
        wake(panel, flight.serial, timings.CUE_SECONDS, jolt.KEY)
        return
    end
    fly(route, flight, nil, false)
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
        end
        advance(route, flight, flight.phase, timings.STROKE_SECONDS, nil)
    end
end

return table.freeze(dispatch)
