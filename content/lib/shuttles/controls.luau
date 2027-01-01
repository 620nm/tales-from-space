local berths = require("@lib/shuttles/berths")
local blast = require("@lib/shuttles/blast")
local cargo = require("@lib/shuttles/cargo")
local dispatch = require("@lib/shuttles/dispatch")
local engines = require("@lib/shuttles/engines")
local flight_wakes = require("@lib/shuttles/flight_wakes")
local helm = require("@lib/shuttles/helm")
local holes = require("@lib/shuttles/holes")
local jolt = require("@lib/shuttles/jolt")
local keeper = require("@lib/shuttles/keeper")
local passengers = require("@lib/shuttles/passengers")
local set_down = require("@lib/shuttles/set_down")
local ship_maps = require("@lib/shuttles/ship_maps")
local warning = require("@lib/shuttles/warning")

local controls = {}
local STATUS = "lunatic/tfs:lib.shuttle."
controls.PREFIX = STATUS
-- A landing can kill, so one of these grants must be carried to send a ship.
-- Scheduled flights ask nobody.
local LAUNCH_ACCESS: AccessRequirementSpec = {
    any = { "station.command", "station.engineering", "station.supply" },
}
controls.LABELS = table.freeze({
    "a", "b", "c", "free_hand", "offline", "unattended", "boarding_up", "boarding_down", "hatches",
    "flying_up", "flying_down", "surface", "terminal", "blocked", "loading", "unloading",
    "waiting", "stalled", "unsafe", "power", "loaded", "returning",
    "landed_a", "landed_b", "landed_c", "clear_pad", "access_denied",
    "scheduled_a", "scheduled_b", "scheduled_terminal",
    "no_sky", "no_aloft", "blocked_site", "blocked_ground", "blocked_ship", "blocked_busy", "turn_back",
    "diverted", "helm", "steer", "stopped_ship", "stopped_wall", "stopped_roof", "stopped_edge", "stopped_power",
    "resting", "landing", "landed_spot", "unkept", "homeward", "in_way_a", "in_way_b", "in_way_c",
    "stopped_built", "stopped_cables", "stopped_ground", "stopped_other", "hull_open",
})

-- Why the engine refuses a move, in the words of whoever reads a console.
local WHY: { [string]: string } = {
    site_taken = "site",
    placement_taken = "site",
    overlap = "site",
    bounds = "site",
    volume = "site",
    unknown_site = "site",
    support = "ground",
    cavity = "ground",
    clearance = "ground",
    straddler = "ship",
    facing = "ship",
    external_dependency = "ship",
    network = "ship",
    matter = "ship",
    unsupported = "ship",
    occupied = "site",
    limit = "ship",
    queue_full = "busy",
    reserved = "busy",
    active_work = "busy",
}
table.freeze(WHY)

-- The eight ways a ship can lie from its ground berth, for a reader without a map.
controls.WAYS = table.freeze({ "north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest" })
local function compass(x: number, y: number): string
    local far, near = math.max(math.abs(x), math.abs(y)), math.min(math.abs(x), math.abs(y))
    local slanted = near * 2 > far
    local up = if y < 0 then "north" else "south"
    local side = if x < 0 then "west" else "east"
    if slanted then
        return up .. side
    end
    return if math.abs(y) >= math.abs(x) then up else side
end

local function scheduled_stop(route: berths.Route, flight: berths.Flight): string
    return if flight.target == "terminal" then "scheduled_terminal" else "scheduled_" .. route.letter
end

-- A notice runs at the receiving console. Only nearby viewers see the line.
function controls.timer(ev: TimerFirePayload): ()
    -- A beacon or a repeating outline can survive a change of trip serial.
    local deadline = ev.payload.due
    if deadline ~= nil and flight_wakes.waiting(ev, ev.payload.serial ~= 0 and ev.key ~= warning.PULSE) then
        return
    end
    if ev.key == warning.PULSE then
        warning.fire(ev)
        return
    elseif engines.owns(ev.key) then
        engines.fire(ev)
        return
    elseif ev.key == blast.LANDING then
        blast.fire(ev)
        return
    elseif ev.key == jolt.KEY then
        jolt.fire(ev)
        return
    elseif ev.key == helm.WATCH then
        helm.watch(ev)
        return
    elseif ev.key == dispatch.BROKE then
        set_down.broke(ev)
        return
    elseif ev.key == keeper.SPEAK then
        keeper.speak(ev)
        return
    elseif ev.key == set_down.WAIT then
        set_down.wait(ev)
        return
    elseif ev.key == set_down.TEND then
        set_down.tend(ev)
        return
    elseif ev.key == dispatch.DOORS then
        dispatch.doors(ev)
        return
    elseif ev.key == dispatch.GANGWAY then
        dispatch.gangway(ev)
        return
    elseif ev.key == dispatch.CALL then
        dispatch.call(ev)
        return
    elseif ev.key == dispatch.COMMIT then
        dispatch.commit(ev)
        return
    elseif ev.key == dispatch.CROSS then
        dispatch.cross(ev)
        return
    elseif ev.key == dispatch.APPROACH then
        dispatch.approach(ev)
        return
    elseif ev.key == dispatch.SHED then
        dispatch.shed(ev)
    elseif ev.key == dispatch.SKY then
        dispatch.sky(ev)
        return
    elseif ev.key == dispatch.EMPTY then
        dispatch.empty(ev)
        return
    elseif ev.key ~= dispatch.NOTICE then
        dispatch.fire(ev)
        return
    end
    local console = ev.scope_entity
    local tile = if console then console.tile else nil
    local route, flight = berths.route_and_flight(console)
    if not route or not tile or not flight or flight.serial ~= ev.payload.serial or berths.voice(route, flight, flight.target) ~= console then
        return
    end
    local place = if flight.target == "spot" then "spot" else route.letter
    local line = if passengers.scheduled(route) then scheduled_stop(route, flight) else "landed_" .. place
    sim.message.broadcast({ at = tile, radius = 7, message = sim.msg(STATUS .. line, {}) })
end

local function status(route: berths.Route, flight: berths.Flight): Message
    -- Whoever reads it is in the round, so the first trip is due.
    local phase = if flight.phase == dispatch.EXPECTING then "boarding" else flight.phase
    if phase == "blocked" then
        local why = if flight.reason then WHY[flight.reason] else nil
        phase = if why then "blocked_" .. why else phase
    elseif phase == "flying" and flight.reason == "diverted" then
        phase = "diverted"
    elseif phase == "no_sky" and ship_maps.skyless(route.letter) then
        phase = "no_aloft"
    elseif phase == dispatch.HELM and flight.target == "spot" then
        phase = "landing"
    elseif phase == "boarding" and flight.hold then
        phase = if flight.target == "terminal" then "loaded" else "returning"
    elseif phase == "boarding" or phase == "flying" then
        return sim.msg(STATUS .. phase .. (if flight.target == "apron" then "_down" else "_up"), {})
    elseif phase == "ready" and flight.target == "spot" then
        phase = "resting"
    elseif phase == "ready" and passengers.scheduled(route) then
        phase = scheduled_stop(route, flight)
    elseif phase == "ready" then
        phase = if flight.hold then "waiting" elseif flight.target == "apron" then "surface" else "terminal"
    end
    return sim.msg(STATUS .. phase, {})
end

local function offline(subject: Handle?): Message
    if subject and subject.prototype == helm.PROTOTYPE and berths.away(subject) then
        return sim.msg(STATUS .. "unkept", {})
    end
    local word = if subject and berths.unattended(subject) then "unattended" else "offline"
    return sim.msg(STATUS .. word, {})
end

local function open(route: berths.Route, flight: berths.Flight): boolean
    local instance = berths.aboard(route, flight)
    return instance ~= nil and #holes.find(instance, route.placement) > 0
end

local function gauge(flight: berths.Flight, hold: EntityRef): Message
    local vessel = sim.resolve(hold)
    local liters = if vessel then cargo.liters(vessel) else nil
    if not liters then
        return sim.msg(STATUS .. "unsafe", {})
    end
    return sim.msg(STATUS .. "gauge", {
        volume = sim.qty(liters, "l"),
        capacity = sim.qty(cargo.CAPACITY_L, "l"),
        delivered = sim.qty(flight.delivered, "l"),
    })
end

function controls.use(ev: InteractionUsePayload): boolean | { refused: string }
    if ev.canceled then
        return false
    end
    if ev.implement then
        sim.message.send({ recipient = ev.actor, message = sim.msg(STATUS .. "free_hand", {}) })
        return true
    elseif not sim.access.check({ actor = ev.actor, requires = LAUNCH_ACCESS }).allowed then
        return { refused = STATUS .. "access_denied" }
    end
    local route, flight = berths.editable_trip(ev.subject)
    if not route or not flight then
        local sent = ev.subject.prototype == helm.PROTOTYPE and keeper.send_home(ev.subject, ev.actor)
        sim.message.send({ recipient = ev.actor, message = if sent then sim.msg(STATUS .. "homeward", {}) else offline(ev.subject) })
        return true
    end
    -- In flight the cabin panel is the helm. A refused landing comes first: there
    -- a press sends the ship to its other berth.
    if not passengers.scheduled(route) and ev.subject.prototype == helm.PROTOTYPE
        and (flight.phase == "flying" or flight.phase == dispatch.HELM) then
        helm.take(ev.subject, route, flight, ev.actor)
        return true
    end
    local other, surveyed = berths.squatter(route)
    if not surveyed then
        return { refused = STATUS .. "offline" }
    end
    local berth: berths.Stop? = if ev.subject == route.ground then "apron" elseif ev.subject == route.upper then "terminal" else nil
    dispatch.operate(route, flight, ev.actor, berth)
    sim.message.send({ recipient = ev.actor, message = status(route, flight) })
    if flight.phase == "boarding" and open(route, flight) then
        sim.message.send({ recipient = ev.actor, message = sim.msg(STATUS .. "hull_open", {}) })
    end
    if other then
        sim.message.send({ recipient = ev.actor, message = sim.msg(STATUS .. "in_way_" .. other, {}) })
    end
    if flight.hold then
        sim.message.send({ recipient = ev.actor, message = gauge(flight, flight.hold) })
    end
    return true
end

function controls.examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local route, flight = berths.route_and_flight(ev.subject)
    if not route or not flight then
        lines[#lines + 1] = { key = STATUS .. "offline", message = offline(ev.subject) }
        return { lines = lines }
    end
    lines[#lines + 1] = { key = STATUS .. "route", message = sim.msg(STATUS .. route.letter, {}) }
    lines[#lines + 1] = { key = STATUS .. "schedule", message = status(route, flight) }
    local other = berths.squatter(route)
    if other then
        lines[#lines + 1] = { key = STATUS .. "in_way", message = sim.msg(STATUS .. "in_way_" .. other, {}) }
    end
    if open(route, flight) then
        lines[#lines + 1] = { key = STATUS .. "hull_open", message = sim.msg(STATUS .. "hull_open", {}) }
    end
    local away = if flight.at == "spot" then berths.pad(route, flight, "spot") else nil
    local here = route.ground.tile
    if away and here then
        local key = STATUS .. "away_" .. compass(away.gate.x - here.x, away.gate.y - here.y)
        local tiles = math.max(math.abs(away.gate.x - here.x), math.abs(away.gate.y - here.y))
        lines[#lines + 1] = { key = key, message = sim.msg(key, { tiles = sim.qty(tiles, "m", { decimals = 0 }) }) }
    end
    local panel = sim.resolve(flight.panel)
    local steered = if panel and flight.phase == dispatch.HELM then helm.read(panel) else nil
    local why = if steered and steered.reason then "stopped_" .. steered.reason else nil
    if why and table.find(controls.LABELS, why) then
        lines[#lines + 1] = { key = STATUS .. "stopped", message = sim.msg(STATUS .. why, {}) }
    end
    if flight.phase == "flying" and not passengers.scheduled(route) then
        lines[#lines + 1] = { key = STATUS .. "steer", message = sim.msg(STATUS .. "steer", {}) }
    end
    if flight.phase == "blocked" and flight.at == "transit" and not passengers.scheduled(route) then
        lines[#lines + 1] = { key = STATUS .. "turn_back", message = sim.msg(STATUS .. "turn_back", {}) }
    end
    if flight.hold then
        lines[#lines + 1] = { key = STATUS .. "gauge", message = gauge(flight, flight.hold) }
    end
    return { lines = lines }
end

return table.freeze(controls)
