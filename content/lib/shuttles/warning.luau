-- The pad and the cabin hear one warning. Only then can a trip count down.
local observe = require("@lib/observation/observe")
local berths = require("@lib/shuttles/berths")
local call = require("@lib/shuttles/call")
local flight_wakes = require("@lib/shuttles/flight_wakes")
local passengers = require("@lib/shuttles/passengers")
local timings = require("@lib/shuttles/timings")

local warning = {}
type Service = { read letter: string, read placement: string }
warning.PULSE = "marking"
warning.MESSAGES = "lunatic/tfs:lib.shuttle.approach_"
warning.CLEAR_PAD = "lunatic/tfs:lib.shuttle.clear_pad"
warning.LEDGER_KIND = "lunatic/tfs:landing_warned"
local HEARD_TILES = 7
-- How long the time outlasts the pulse that sent it, so that the next one leaves
-- no gap, and the moment itself, should the ship come late. The landing ends it.
local TEXT_SLACK_SECONDS = 0.3
-- The outline is drawn for a north bow, and has a turned copy for the others.
local MARKS: { [number]: { [number]: string } } = {
    [0] = { [1] = "", [-1] = "_south" },
    [-1] = { [0] = "_east" },
    [1] = { [0] = "_west" },
}
table.freeze(MARKS)

-- Tell whoever stands inside the outline, on the pad or on something built one
-- level up, where the roof comes down. They may be out of sight of the gate, and
-- a wall does not stop a loudspeaker. A beacon speaks and is not told, and
-- nothing lands on an observer.
local function clear_pad(speaker: Handle?, pad: berths.Frame, hull: berths.Hull, nearby: { Handle }): number
    local told = 0
    for _, body in nearby do
        local at = body.tile
        local ghost = sim.tag.has({ entity = body, tag = observe.BODY_TAG })
        if at and body ~= speaker and not ghost and berths.under_either(hull, pad, at) then
            sim.message.send({ recipient = body, message = sim.msg(warning.CLEAR_PAD, {}) })
            told += 1
        end
    end
    return told
end

-- The outline for `seconds`, and in it the word and the time `left` to the
-- landing. All of it lies on the middle of the pad.
function warning.mark(pad: berths.Frame, hull: berths.Hull, seconds: number, left: number?): ()
    local middle = berths.middle(hull, pad)
    if not middle then
        return
    end
    local side = MARKS[pad.aft_x][pad.aft_y]
    sim.visual.emit({ effect = hull.marking .. side, at = middle, duration = seconds })
    if left then
        local lasts = math.min(left, seconds) + TEXT_SLACK_SECONDS
        sim.visual.emit({ effect = hull.countdown .. side, at = middle, countdown = left, duration = lasts })
    end
end

-- Takes the word and the time away at once.
function warning.unmark(pad: berths.Frame, hull: berths.Hull): ()
    local middle = berths.middle(hull, pad)
    if middle then
        local side = MARKS[pad.aft_x][pad.aft_y]
        sim.visual.emit({ effect = hull.countdown .. side, at = middle, duration = 0 })
    end
end

-- Run at an entity or a player. The public call and outline require an anchor.
-- Survey the pad first. The cabin call completes its own survey before sending
-- anything. On either interruption the caller retries both in a fresh handler.
function warning.give(
    speaker: Handle?, service: Service, site: string, pad: berths.Frame, deck: berths.Frame, hull: berths.Hull
): boolean
    local center = berths.middle(hull, pad)
    local nearby = if center then berths.nearby_bodies(hull, center) else nil
    local seconds = timings.LANDING_WARNING_SECONDS
    if not nearby or not call.give(hull, deck, service.placement, false, seconds) then
        return false
    end
    local name = if site == "spot_" .. service.letter then hull.ship else service.letter
    sim.message.broadcast({
        at = (if speaker and speaker.prototype ~= berths.BEACON then speaker.tile else nil) or pad.gate,
        radius = HEARD_TILES,
        message = sim.msg(warning.MESSAGES .. name, {
            time = sim.qty(seconds, "s", { decimals = 0 }),
        }),
    })
    local told = clear_pad(speaker, pad, hull, nearby)
    sim.ledger.record({
        kind = warning.LEDGER_KIND,
        fields = { console = speaker, placement = service.placement, site = site, on_pad = told },
    })
    warning.mark(pad, hull, timings.MARKING_PULSE_SECONDS, seconds)
    return true
end

function warning.trip(route: berths.Route, flight: berths.Flight, target: berths.Stop): boolean
    local pad, deck = berths.pad(route, flight, target), berths.deck(route, flight)
    if not pad or not deck then
        return false
    end
    local voice = berths.voice(route, flight, target)
    return warning.give(voice, route, berths.destination(route, target), pad, deck, berths.hull(flight))
end

-- The outline repeats until the ship has left the air.
function warning.fire(ev: TimerFirePayload): ()
    local console = ev.scope_entity
    local route, flight = berths.editable_trip(console)
    if not console or not route or not flight or not flight.warned or berths.voice(route, flight, flight.target) ~= console then
        return
    end
    local pad = berths.pad(route, flight, flight.target)
    berths.measure(route, flight)
    local hull = berths.hull(flight)
    -- One steered by hand is not coming down, unless its pilot sets it down.
    if not pad or berths.stop(route, flight) ~= "transit" or (flight.phase == "helm" and flight.descent ~= "down") then
        return
    end
    -- Use the next landing attempt, even if its timer is shorter. A spot's
    -- brief retries fit in one timer and carry no landing deadline.
    local left = if flight.land_tick then passengers.remaining(flight.land_tick)
        else sim.timer.remaining({ scope = route.ground, id = berths.TIMER, key = flight_wakes.TRIP })
    warning.mark(pad, hull, timings.MARKING_PULSE_SECONDS, left)
    flight_wakes.schedule({
        scope = console,
        id = berths.TIMER,
        key = warning.PULSE,
        delay_seconds = timings.MARKING_PULSE_SECONDS,
        payload = { serial = flight.serial },
    })
end

return table.freeze(warning)
