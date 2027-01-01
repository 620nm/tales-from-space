-- A pilot sets a ship down where it hovers. The spot becomes one more stop of
-- the trip, with a berth's warning, crush and blast (warning, crush, blast).
-- The ship slides over a whole tile, then a beacon is laid there to speak for the
-- place. The ten seconds run from the completed warning. Then it comes down
-- on its tick with the beacon or without.
local berths = require("@lib/shuttles/berths")
local dispatch = require("@lib/shuttles/dispatch")
local helm = require("@lib/shuttles/helm")
local keeper = require("@lib/shuttles/keeper")
local timings = require("@lib/shuttles/timings")
local warning = require("@lib/shuttles/warning")

local set_down = {}
set_down.ACTION = "land"
-- Runs at the console that keeps the trip: lays the beacon, and looks after it.
set_down.TEND = "spot_beacon"
-- Runs there while a ship that is to land still glides.
set_down.WAIT = "spot_wait"
local WAIT_SECONDS = 0.1
-- How often a beacon is laid before the ship gives the spot up.
local LAY_TRIES = 3
local LAY_SECONDS = 0.5
-- What the panel goes on showing after a refusal.
local REFUSALS: { [string]: helm.Reason } = { built = "built", cables = "cables", ground = "ground", ship = "ship", other = "other" }
table.freeze(REFUSALS)

local function say(body: Handle, word: string): ()
    sim.message.send({ recipient = body, message = sim.msg(helm.MESSAGES .. word, {}) })
end

local function lay(route: berths.Route, flight: berths.Flight): ()
    local pad = berths.pad(route, flight, "spot")
    if pad then
        sim.body.spawn({ plan = berths.BEACON, at = pad.gate, token = route.placement })
    end
end

local function goal(pad: berths.Frame): helm.Spot
    return { at = pad.gate, turns = berths.turns(pad) }
end

local function tend_after(route: berths.Route, flight: berths.Flight, seconds: number): ()
    dispatch.wake(route.ground, flight.serial, seconds, set_down.TEND)
end

-- The ship is at rest, and `state` has the answer of the ground below.
local function begin(panel: Handle, route: berths.Route, flight: berths.Flight, state: helm.Helm, pilot: Handle): ()
    local pad = state.pad
    if state.site ~= "free" or not pad then
        say(pilot, "land_" .. tostring(state.site))
        return
    end
    local home = route.ground.tile
    local at = if home then sim.map_tile(home, pad.x, pad.y, pad.z) else nil
    if not at or helm.ease(panel, { at = at, turns = pad.turns }) then
        say(pilot, "not_now")
        return
    end
    say(pilot, "landing")
    dispatch.bind(route, flight, pad, pilot)
    helm.keep_watch(route, flight)
    -- A body is spawned by nobody's hand, so the console lays the beacon.
    tend_after(route, flight, timings.CUE_SECONDS)
end

local function gliding(state: helm.Helm): boolean
    return state.x ~= 0 or state.y ~= 0 or state.height ~= 0
end

-- The pilot's order, from the panel. A ship that still glides stops first, and the
-- ground is looked at anew before anything is said below.
function set_down.act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.action ~= set_down.ACTION then
        return helm.act(ev)
    end
    local panel = ev.subject
    local state = helm.read(panel)
    local route, flight = berths.editable_trip(panel)
    if not state or state.pilot ~= ev.actor:ref() or not route or not flight or flight.phase ~= dispatch.HELM or flight.descent then
        return true
    end
    if gliding(state) then
        say(ev.actor, "land_waits")
    end
    helm.stop_to_land(panel)
    dispatch.wake(route.ground, flight.serial, WAIT_SECONDS, set_down.WAIT)
    return true
end

-- Runs at the console that keeps the trip, until the ship has stopped and the ground
-- has answered, or its pilot wants something else.
function set_down.wait(ev: TimerFirePayload): ()
    local route, flight = berths.editable_trip(ev.scope_entity)
    local panel = if flight then sim.resolve(flight.panel) else nil
    local state = if panel then helm.read(panel) else nil
    if not route or not flight or not panel or not state or not state.waits or flight.serial ~= ev.payload.serial then
        return
    end
    local pilot = if state.pilot then sim.resolve(state.pilot) else nil
    if pilot and (gliding(state) or not state.site) then
        dispatch.wake(route.ground, flight.serial, WAIT_SECONDS, set_down.WAIT)
        return
    end
    helm.waited(panel)
    if pilot then
        begin(panel, route, flight, state, pilot)
    end
end

-- Runs at the console that keeps the trip, from the order until the ship is down.
function set_down.tend(ev: TimerFirePayload): ()
    local route, flight = berths.editable_trip(ev.scope_entity)
    local pad = if route and flight then berths.pad(route, flight, "spot") else nil
    if not route or not flight or not pad or flight.target ~= "spot" or flight.serial ~= ev.payload.serial then
        return
    end
    local panel = sim.resolve(flight.panel)
    if flight.descent == "ease" then
        local state = if panel then helm.read(panel) else nil
        if panel and helm.over(panel, goal(pad)) then
            flight.descent = "lay"
        elseif not state or not state.ease_tick then
            -- Something was in the way up there, and the panel has said so.
            dispatch.break_off(route, flight, nil)
            return
        end
        dispatch.save(route, flight)
        tend_after(route, flight, timings.CUE_SECONDS)
    elseif flight.descent == "lay" then
        flight.tries += 1
        if flight.tries > LAY_TRIES then
            dispatch.break_off(route, flight, "beacon")
            return
        end
        dispatch.save(route, flight)
        lay(route, flight)
        tend_after(route, flight, LAY_SECONDS)
    else
        local beacon = berths.voice(route, flight, "spot")
        if not beacon then
            lay(route, flight)
        elseif beacon.tile ~= pad.gate then
            sim.entity.transfer({ entity = beacon, to = pad.gate, reason = "landing_beacon" })
        end
        tend_after(route, flight, LAY_SECONDS)
    end
end

-- A landing is called off. It runs first at the console that keeps the trip, and
-- then at the panel, which alone can be heard in the cabin.
function set_down.broke(ev: TimerFirePayload): ()
    local speaker = ev.scope_entity
    local route, flight = berths.editable_trip(speaker)
    if not speaker or not route or not flight or flight.serial ~= ev.payload.serial then
        return
    end
    local reason = flight.reason
    if speaker ~= route.ground then
        local tile = speaker.tile
        if tile and reason then
            sim.message.broadcast({ at = tile, radius = 7, message = sim.msg(helm.MESSAGES .. "broke_" .. reason, {}) })
        end
        return
    end
    local panel = sim.resolve(flight.panel)
    if not panel then
        dispatch.give_back(route, flight)
        return
    end
    helm.break_off(panel, if reason then REFUSALS[reason] else nil)
    helm.keep_watch(route, flight)
    dispatch.wake(panel, flight.serial, timings.CUE_SECONDS, dispatch.BROKE)
end

local function beacon_trip(ev: EntitySpawnDonePayload): (berths.Route?, berths.Flight?)
    local at = ev.at
    if at and type(ev.token) == "string" then
        local route, flight = berths.serving(at.instance, ev.token)
        return route, flight
    end
    return nil, nil
end

-- A beacon lies. The first one starts the survey; a later one takes over
-- where the lost one stopped.
function set_down.laid(ev: EntitySpawnDonePayload): ()
    local beacon = ev.entity
    if not beacon or (type(ev.token) == "string" and keeper.laid(beacon, ev.token)) then
        return
    end
    local route, current = beacon_trip(ev)
    local pad = if route and current then berths.pad(route, current, "spot") else nil
    if not route or not current or not pad or current.target ~= "spot" or berths.voice(route, current, "spot") then
        sim.entity.despawn({ entity = beacon })
        return
    end
    local flight = table.clone(current)
    flight.beacon = beacon:ref()
    sim.field.set({ entity = beacon, key = berths.SERVICE, value = { ground = route.ground:ref(), away = false } })
    if flight.descent == "lay" then
        local clock = timings.CUE_SECONDS + timings.LANDING_SECONDS
        local panel = sim.resolve(flight.panel)
        if not panel or helm.set_down(panel, goal(pad)) then
            dispatch.break_off(route, flight, nil)
            return
        end
        -- Hand the beacon retry's slot to the trip before any auxiliary wake.
        sim.timer.cancel({ scope = route.ground, id = dispatch.TIMER, key = set_down.TEND })
        dispatch.come_down(route, flight, clock)
        tend_after(route, flight, LAY_SECONDS)
    else
        dispatch.save(route, flight)
        if flight.warned then
            dispatch.wake(beacon, flight.serial, timings.CUE_SECONDS, warning.PULSE)
        end
    end
end

return table.freeze(set_down)
