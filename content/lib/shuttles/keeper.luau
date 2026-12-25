-- Lands a ship whose console is gone. A trip is kept at a console somebody can
-- break, so its landing is written down here as well, under a timer of the round,
-- which hangs on nothing in the world. While the console stands the keeper only
-- looks on. Without it the ship comes down on its tick all the same, after ten
-- seconds of warning, and crushes.
local berths = require("@lib/shuttles/berths")
local blast = require("@lib/shuttles/blast")
local course = require("@lib/shuttles/course")
local crush = require("@lib/shuttles/crush")
local doors = require("@lib/shuttles/doors")
local landing_move = require("@lib/shuttles/landing_move")
local loose = require("@lib/shuttles/loose")
local ship_maps = require("@lib/shuttles/ship_maps")
local timings = require("@lib/shuttles/timings")
local warning = require("@lib/shuttles/warning")

local keeper = {}
keeper.TIMER = "lunatic/tfs:shuttle_keeper"
-- Before the letter in the token of a beacon that the keeper laid.
local LAID = "kept_"
-- For a refusal that passes by itself.
local PASSING_TRIES = 4
local PASSING_SECONDS = 0.25
-- How often a ship that is down is looked at until its doors are free. A gate
-- without power keeps them shut meanwhile.
local DOOR_TRIES = 30

-- A landing in plain values: where the bow comes to, the way it points, and
-- whether the people there were warned.
type Landing = {
    letter: string,
    placement: string,
    ship: string,
    site: string,
    pad: berths.Pad,
    home: string,
    home_pad: berths.Pad,
    spot: boolean,
    warned: boolean,
    clearing: boolean,
    tries: number,
    sender: string?,
    sender_name: string?,
    -- Where its bow stands, once the ship is down.
    down: TileAddress?,
}

-- By the letter of the service: the landing its timer stands for, which is more
-- than a timer can carry, and the answers still owed.
local kept: { [string]: Landing } = {}
local asked: { [string]: { request: RequestId, landing: Landing } } = {}

local function arm(landing: Landing, seconds: number): ()
    kept[landing.letter] = landing
    sim.timer.schedule({
        scope = "round",
        id = keeper.TIMER,
        key = landing.letter,
        delay_seconds = seconds,
        payload = nil,
    })
end

local function plain(pad: berths.Frame): berths.Pad
    return { x = pad.gate.x, y = pad.gate.y, z = pad.gate.z, turns = berths.turns(pad) }
end

-- Writes down how this trip ends: `warned`, that it lands `seconds` from now, or
-- else that people are to be warned then. Until they are it ends at a berth.
function keeper.keep(route: berths.Route, flight: berths.Flight, warned: boolean, seconds: number): ()
    local home: berths.Stop = if flight.target == "spot" then flight.home or "apron" else flight.target
    local stop: berths.Stop = if warned then flight.target else home
    local pad, home_pad = berths.pad(route, flight, stop), berths.pad(route, flight, home)
    if not pad or not home_pad then
        return
    end
    arm({
        letter = route.letter,
        placement = route.placement,
        ship = berths.hull(flight).ship,
        site = berths.destination(route, stop),
        pad = plain(pad),
        home = berths.destination(route, home),
        home_pad = plain(home_pad),
        spot = stop == "spot",
        warned = warned,
        clearing = false,
        tries = 0,
        sender = flight.sender,
        sender_name = flight.sender_name,
    }, seconds)
end

-- The ship's own map while the ship is on it, and the map it flies over.
local function aloft(landing: Landing): (MapInstance?, MapInstance?)
    local sky = ship_maps.of(landing.letter)
    if not sky or not berths.lies(sky, landing.placement, landing.ship) then
        return nil, nil
    end
    local pose = sim.chart.pose({ guest = sky })
    return sky, if pose then pose.base else berths.home(landing.home)
end

local function pad_of(landing: Landing, base: MapInstance): berths.Frame?
    local corner = base:tile(0, 0)
    local pad = landing.pad
    local at = if corner then sim.map_tile(corner, pad.x, pad.y, pad.z) else nil
    return if at then berths.frame(at, pad.turns) else nil
end

-- What the lost console would have done ten seconds before the landing. A timer of
-- the round stands nowhere, so a beacon is laid to be seen and heard (`laid`).
local function warn(landing: Landing, sky: MapInstance, base: MapInstance): ()
    local pad, lies = pad_of(landing, base), berths.lies(sky, landing.placement, landing.ship)
    landing.warned = true
    arm(landing, timings.LANDING_WARNING_SECONDS)
    if pad and lies then
        course.landing(lies, pad)
        warning.record(nil, landing.placement, landing.site, pad, berths.hull_of(landing.ship))
        sim.body.spawn({ plan = berths.BEACON, at = pad.gate, token = LAID .. landing.letter })
    end
end

-- Whether this is a beacon of the keeper's, which then speaks at once.
function keeper.laid(beacon: Handle, token: string): boolean
    if string.sub(token, 1, #LAID) ~= LAID then
        return false
    end
    local letter = string.sub(token, #LAID + 1)
    local landing, at = kept[letter], beacon.tile
    local pad = if landing and at then pad_of(landing, at.instance) else nil
    if not landing or not pad or pad.gate ~= at then
        sim.entity.despawn({ entity = beacon })
        return true
    end
    local left = sim.timer.remaining({ scope = "round", id = keeper.TIMER, key = letter })
    warning.speak(pad, berths.hull_of(landing.ship), letter, left or timings.LANDING_WARNING_SECONDS)
    return true
end

local function order(landing: Landing, sky: MapInstance, base: MapInstance): ()
    local pad = pad_of(landing, base)
    -- Asked again should no answer come.
    arm(landing, timings.RETRY_SECONDS)
    if pad then
        crush.expect({
            pad = pad,
            hull = berths.hull_of(landing.ship),
            placement = landing.placement,
            site = landing.site,
            sender = landing.sender,
            sender_name = landing.sender_name,
        })
    end
    local request = if landing.spot and pad
        then landing_move.to_spot(sky, landing.placement, pad.gate, landing.pad.turns, landing.clearing)
        else landing_move.to_site(sky, landing.placement, base, landing.site)
    asked[landing.letter] = { request = request, landing = landing }
end

-- The people aboard come out, though nobody keeps the trip any more.
local function free(landing: Landing, gate: TileAddress): ()
    local pad = berths.lies(gate.instance, landing.placement, landing.ship)
    kept[landing.letter] = nil
    if pad and doors.release(doors.at(pad)) ~= "clear" and landing.tries < DOOR_TRIES then
        landing.tries += 1
        arm(landing, timings.DOOR_RETRY_SECONDS)
    end
end

local function landed(landing: Landing, base: MapInstance): ()
    local pad = berths.lies(base, landing.placement, landing.ship)
    if not pad then
        return
    end
    blast.still(pad)
    for _, body in sim.query.range(pad.gate, 0, { kind = "body" }) do
        local read = sim.body.read(body)
        if read and read.plan == berths.BEACON then
            sim.entity.despawn({ entity = body })
        end
    end
    landing.down, landing.tries = pad.gate, 0
    arm(landing, timings.BOLT_SECONDS)
end

function keeper.fire(ev: TimerFirePayload): ()
    local landing = if ev.key then kept[ev.key] else nil
    if not landing then
        return
    elseif landing.down then
        free(landing, landing.down)
        return
    end
    local sky, base = aloft(landing)
    if not sky or not base then
        kept[landing.letter] = nil
        return
    end
    local route = berths.serving(base, landing.placement)
    local flight = if route then berths.flight(route) else nil
    if route and flight then
        keeper.keep(route, flight, false, timings.RETRY_SECONDS)
    elseif not landing.warned then
        warn(landing, sky, base)
    else
        order(landing, sky, base)
    end
end

-- The answer to an order of the keeper's: a timer hears only its own.
function keeper.moved(ev: MapsMoveRegionDonePayload): ()
    loose.moved(ev)
    local landing: Landing? = nil
    for letter, entry in asked do
        if entry.request == ev.request then
            landing = entry.landing
            asked[letter] = nil
            break
        end
    end
    if not landing then
        return
    end
    local reason: string = if ev.reason then ev.reason else "unanswered"
    if ev.result == "done" then
        local map = ev.map
        if map then
            landed(landing, map.instance)
        end
    elseif berths.PASSING[reason] and landing.tries < PASSING_TRIES then
        landing.tries += 1
        arm(landing, PASSING_SECONDS)
    elseif landing.spot and not landing.clearing and not landing_move.in_the_way(ev.blockers) then
        landing.clearing = true
        local sky, base = aloft(landing)
        if sky and base then
            order(landing, sky, base)
        end
    else
        landing.tries = 0
        if landing.spot then
            -- That leaves the ship its berth, where people are warned first.
            landing.spot, landing.warned = false, false
            landing.site, landing.pad = landing.home, landing.home_pad
        end
        arm(landing, timings.RETRY_SECONDS)
    end
end

return table.freeze(keeper)
