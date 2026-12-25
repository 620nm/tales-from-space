-- What the ground says and shows before a ship comes down on it, at a berth or
-- anywhere else. Each step runs at whatever speaks for the place (berths.voice).
local observe = require("@lib/observation/observe")
local berths = require("@lib/shuttles/berths")
local timings = require("@lib/shuttles/timings")

local warning = {}
warning.START = "warning"
warning.PULSE = "marking"
warning.MESSAGES = "lunatic/tfs:lib.shuttle.approach_"
warning.CLEAR_PAD = "lunatic/tfs:lib.shuttle.clear_pad"
warning.LEDGER_KIND = "lunatic/tfs:landing_warned"
local SOUND = "landing_warning"
local HEARD_TILES = 7
-- How long the time outlasts the pulse that sent it, or the landing.
local TEXT_SLACK_SECONDS = 0.1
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
local function clear_pad(speaker: Handle?, pad: berths.Frame, hull: berths.Hull): number
    local center = berths.middle(hull, pad)
    if not center then
        return 0
    end
    local told = 0
    for up = 0, 1 do
        local middle = sim.map_tile(center, center.x, center.y, center.z + up)
        if middle then
            for _, body in sim.query.range(middle, berths.reach(hull), { kind = "body" }) do
                local at = body.tile
                local ghost = sim.tag.has({ entity = body, tag = observe.BODY_TAG })
                if at and body ~= speaker and not ghost and at.z == middle.z and berths.under_either(hull, pad, at) then
                    sim.message.send({ recipient = body, message = sim.msg(warning.CLEAR_PAD, {}) })
                    told += 1
                end
            end
        end
    end
    return told
end

-- The outline for `seconds`, and in it the word and the time `left` to the next
-- try at landing. All of it lies on the middle of the pad.
function warning.mark(pad: berths.Frame, hull: berths.Hull, seconds: number, left: number?): ()
    local middle = berths.middle(hull, pad)
    if not middle then
        return
    end
    local side = MARKS[pad.aft_x][pad.aft_y]
    sim.visual.emit({ effect = hull.marking .. side, at = middle, duration = seconds })
    if left then
        -- Until the next pulse replaces it, but not past the moment itself.
        local lasts = math.min(left, seconds) + TEXT_SLACK_SECONDS
        sim.visual.emit({ effect = hull.countdown .. side, at = middle, countdown = left, duration = lasts })
    end
end

-- Takes the word and the time away: the last text at a spot replaces the one
-- before, and this one is gone at once.
function warning.unmark(pad: berths.Frame, hull: berths.Hull): ()
    local middle = berths.middle(hull, pad)
    if middle then
        local side = MARKS[pad.aft_x][pad.aft_y]
        sim.visual.emit({ effect = hull.countdown .. side, at = middle, countdown = 0, duration = timings.CUE_SECONDS })
    end
end

local function call(at: TileAddress, name: string): ()
    sim.message.broadcast({
        at = at,
        radius = HEARD_TILES,
        message = sim.msg(warning.MESSAGES .. name, {
            time = sim.qty(timings.LANDING_WARNING_SECONDS, "s", { decimals = 0 }),
        }),
    })
end

-- Tells whoever is under the ship, and writes it down. `console` is what speaks for
-- the place, unless that is lost.
function warning.record(console: Handle?, placement: string, site: string, pad: berths.Frame, hull: berths.Hull): ()
    sim.ledger.record({
        kind = warning.LEDGER_KIND,
        fields = { console = console, placement = placement, site = site, on_pad = clear_pad(console, pad, hull) },
    })
end

-- The whole of a warning in one, for a place whose console is lost. It runs at the
-- beacon that is laid there instead (keeper.luau).
function warning.speak(pad: berths.Frame, hull: berths.Hull, letter: string, left: number): ()
    call(pad.gate, letter)
    warning.mark(pad, hull, left, left)
    sim.sound.play({ sound = SOUND, at = pad.gate })
end

-- The outline and the tone repeat until the ship has left the air.
function warning.fire(ev: TimerFirePayload): ()
    local console = ev.scope_entity
    local tile = if console then console.tile else nil
    local route = if console then berths.route(console) else nil
    local flight = if route then berths.flight(route) else nil
    if not console or not tile or not route or not flight or berths.voice(route, flight, flight.target) ~= console then
        return
    end
    local pad = berths.pad(route, flight, flight.target)
    berths.measure(route, flight)
    local hull = berths.hull(flight)
    -- One steered by hand is not coming down, unless its pilot sets it down.
    if not pad or berths.stop(route, flight) ~= "transit" or (flight.phase == "helm" and flight.descent ~= "down") then
        return
    end
    if ev.key == warning.START then
        call(tile, if flight.target == "spot" then hull.ship else route.letter)
        warning.record(console, route.placement, berths.destination(route, flight.target), pad, hull)
        sim.field.patch({ entity = route.ground, key = berths.FIELD, fields = { warned = true } })
    end
    -- The trip's own timer says when, so a refused landing shows the retry and a ship
    -- sent elsewhere shows nothing once this pulse has run out.
    local left = sim.timer.remaining({ scope = route.ground, id = berths.TIMER, key = "trip" })
    warning.mark(pad, hull, timings.MARKING_PULSE_SECONDS, left)
    sim.sound.play({ sound = SOUND, at = pad.gate })
    sim.timer.schedule({
        scope = console,
        id = berths.TIMER,
        key = warning.PULSE,
        delay_seconds = timings.MARKING_PULSE_SECONDS,
        payload = { serial = flight.serial },
    })
end

return table.freeze(warning)
