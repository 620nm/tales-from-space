local berths = require("@lib/shuttles/berths")
local blast = require("@lib/shuttles/blast")
local cargo = require("@lib/shuttles/cargo")
local dispatch = require("@lib/shuttles/dispatch")
local engines = require("@lib/shuttles/engines")
local helm = require("@lib/shuttles/helm")
local jolt = require("@lib/shuttles/jolt")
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
    "a", "b", "c", "free_hand", "offline", "boarding_up", "boarding_down", "hatches",
    "flying_up", "flying_down", "surface", "terminal", "blocked", "loading", "unloading",
    "waiting", "stalled", "unsafe", "power", "loaded", "returning",
    "landed_a", "landed_b", "landed_c", "clear_pad", "access_denied",
    "no_sky", "blocked_site", "blocked_ground", "blocked_ship", "blocked_busy", "blocked_heap", "turn_back",
    "diverted", "helm", "steer", "stopped_ship", "stopped_wall", "stopped_edge", "stopped_power",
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
    limit = "heap",
    reserved = "busy",
    active_work = "busy",
}
table.freeze(WHY)

-- A notice runs at the receiving console. Only nearby viewers see the line.
function controls.timer(ev: TimerFirePayload): ()
    if ev.key == warning.START or ev.key == warning.PULSE then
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
    elseif ev.key == dispatch.DOORS then
        dispatch.doors(ev)
        return
    elseif ev.key == dispatch.RESCUE then
        dispatch.rescue(ev)
        return
    elseif ev.key == dispatch.CROSS then
        dispatch.cross(ev)
        return
    elseif ev.key == dispatch.APPROACH then
        dispatch.approach(ev)
        return
    elseif ev.key == dispatch.SKY then
        dispatch.sky(ev)
        return
    elseif ev.key ~= dispatch.NOTICE then
        dispatch.fire(ev)
        return
    end
    local console = ev.scope_entity
    local tile = if console then console.tile else nil
    local route = if console then berths.route(console) else nil
    local flight = if route then berths.flight(route) else nil
    if not route or not tile or not flight or flight.serial ~= ev.payload.serial or berths.voice(route, flight, flight.target) ~= console then
        return
    end
    sim.message.broadcast({ at = tile, radius = 7, message = sim.msg(STATUS .. "landed_" .. route.letter, {}) })
end

local function status(flight: berths.Flight): Message
    local phase = flight.phase
    if phase == "blocked" then
        local why = if flight.reason then WHY[flight.reason] else nil
        phase = if why then "blocked_" .. why else phase
    elseif phase == "flying" and flight.reason == "diverted" then
        phase = "diverted"
    elseif phase == "boarding" and flight.hold then
        phase = if flight.target == "terminal" then "loaded" else "returning"
    elseif phase == "boarding" or phase == "flying" then
        return sim.msg(STATUS .. phase .. (if flight.target == "apron" then "_down" else "_up"), {})
    elseif phase == "ready" then
        phase = if flight.hold then "waiting" elseif flight.target == "apron" then "surface" else "terminal"
    end
    return sim.msg(STATUS .. phase, {})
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
    local route = berths.route(ev.subject)
    local flight = if route then berths.flight(route) else nil
    if not route or not flight then
        sim.message.send({ recipient = ev.actor, message = sim.msg(STATUS .. "offline", {}) })
        return true
    end
    -- In flight the cabin panel is the helm. A refused landing comes first: there
    -- a press sends the ship to its other berth.
    if ev.subject.prototype == helm.PROTOTYPE and (flight.phase == "flying" or flight.phase == dispatch.HELM) then
        helm.take(ev.subject, route, flight, ev.actor)
        return true
    end
    dispatch.operate(route, flight, ev.actor)
    sim.message.send({ recipient = ev.actor, message = status(flight) })
    if flight.hold then
        sim.message.send({ recipient = ev.actor, message = gauge(flight, flight.hold) })
    end
    return true
end

function controls.examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local route = if ev.subject then berths.route(ev.subject) else nil
    local flight = if route then berths.flight(route) else nil
    if not route or not flight then
        lines[#lines + 1] = { key = STATUS .. "offline", message = sim.msg(STATUS .. "offline", {}) }
        return { lines = lines }
    end
    lines[#lines + 1] = { key = STATUS .. "route", message = sim.msg(STATUS .. route.letter, {}) }
    lines[#lines + 1] = { key = STATUS .. "schedule", message = status(flight) }
    local panel = sim.resolve(flight.panel)
    local steered = if panel and flight.phase == dispatch.HELM then helm.read(panel) else nil
    local why = if steered and steered.reason then "stopped_" .. steered.reason else nil
    if why and table.find(controls.LABELS, why) then
        lines[#lines + 1] = { key = STATUS .. "stopped", message = sim.msg(STATUS .. why, {}) }
    end
    if flight.phase == "flying" then
        lines[#lines + 1] = { key = STATUS .. "steer", message = sim.msg(STATUS .. "steer", {}) }
    end
    if flight.phase == "blocked" and flight.at == "transit" then
        lines[#lines + 1] = { key = STATUS .. "turn_back", message = sim.msg(STATUS .. "turn_back", {}) }
    end
    if flight.hold then
        lines[#lines + 1] = { key = STATUS .. "gauge", message = gauge(flight, flight.hold) }
    end
    return { lines = lines }
end

return table.freeze(controls)
