-- Lands a ship whose console is gone. A trip is kept at a console somebody can
-- break, so its landing is written down here as well, under a timer of the round,
-- which hangs on nothing in the world. While the console stands the keeper only
-- looks on. Without it the ship comes down on its tick all the same, after ten
-- seconds of warning, and crushes. A ship that lies in the open without it is
-- sent home from its own panel.
local aboard = require("@lib/shuttles/aboard")
local berths = require("@lib/shuttles/berths")
local blast = require("@lib/shuttles/blast")
local call = require("@lib/shuttles/call")
local course = require("@lib/shuttles/course")
local crush = require("@lib/shuttles/crush")
local doors = require("@lib/shuttles/doors")
local engines = require("@lib/shuttles/engines")
local landing_move = require("@lib/shuttles/landing_move")
local loose = require("@lib/shuttles/loose")
local ship_maps = require("@lib/shuttles/ship_maps")
local timings = require("@lib/shuttles/timings")
local warning = require("@lib/shuttles/warning")

local keeper = {}
keeper.TIMER = "lunatic/tfs:shuttle_keeper"
-- Every two seconds of a landing people were warned of, a look at whether its
-- console still stands. If not, a beacon has to lie there.
keeper.PULSES = "lunatic/tfs:shuttle_keeper_pulse"
-- At that beacon: what the console would show, sound and blow.
keeper.SPEAK = "kept_warning"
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
    grown: boolean?,
    site: string,
    pad: berths.Pad,
    home: string,
    home_pad: berths.Pad,
    spot: boolean,
    warned: boolean,
    -- Nobody has called the landing out yet.
    uncalled: boolean?,
    tries: number,
    sender: string?,
    sender_name: string?,
    -- Whom its doors have crushed, and which look at them comes next, while it is
    -- still about to leave a spot.
    crushed: { EntityRef },
    leaving: number?,
    -- Where its bow stands, once the ship is down.
    down: TileAddress?,
}

-- By the letter of the service: the landing its timer stands for, which is more
-- than a timer can carry, and the answers still owed.
local kept: { [string]: Landing } = {}
local asked: { [string]: { request: RequestId, landing: Landing, lay: berths.Frame? } } = {}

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

local function pulse_after(letter: string, seconds: number): ()
    sim.timer.schedule({ scope = "round", id = keeper.PULSES, key = letter, delay_seconds = seconds, payload = nil })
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
    if warned then
        berths.measure(route, flight)
    end
    arm({
        letter = route.letter,
        placement = route.placement,
        ship = berths.hull(flight).ship,
        grown = flight.grown,
        site = berths.destination(route, stop),
        pad = plain(pad),
        home = berths.destination(route, home),
        home_pad = plain(home_pad),
        spot = stop == "spot",
        warned = warned,
        tries = 0,
        sender = flight.sender,
        sender_name = flight.sender_name,
        crushed = {},
    }, seconds)
    if warned then
        pulse_after(route.letter, timings.MARKING_PULSE_SECONDS)
    end
end

-- The ship's own map while the ship is on it, and the map it flies over.
local function aloft(landing: Landing): (MapInstance?, MapInstance?)
    local sky = ship_maps.of(landing.letter)
    if not sky or not berths.lies(sky, landing.placement) then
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

-- What the lost console would have done ten seconds before the landing.
local function warn(landing: Landing, sky: MapInstance, base: MapInstance): ()
    local pad, lies = pad_of(landing, base), berths.lies(sky, landing.placement)
    landing.warned, landing.uncalled = true, true
    landing.grown = landing.grown or berths.outgrown(sky, landing.placement, berths.hull_of(landing.ship))
    arm(landing, timings.LANDING_WARNING_SECONDS)
    pulse_after(landing.letter, timings.CUE_SECONDS)
    if pad and lies then
        course.landing(lies, pad)
        call.give(berths.hull_of(landing.ship, landing.grown), lies, landing.placement, false, timings.LANDING_WARNING_SECONDS)
        warning.record(nil, landing.placement, landing.site, pad, berths.hull_of(landing.ship, landing.grown))
    end
end

local function beacons(at: TileAddress): { Handle }
    local found: { Handle } = {}
    for _, body in sim.query.range(at, 0, { kind = "body" }) do
        local read = sim.body.read(body)
        found[#found + 1] = if read and read.plan == berths.BEACON then body else nil
    end
    return found
end

-- A timer of the round stands nowhere to be seen or heard. That takes a beacon, and
-- another one when it is lost.
function keeper.pulse(ev: TimerFirePayload): ()
    local letter = ev.key
    local landing = if letter then kept[letter] else nil
    if not letter or not landing or not landing.warned or landing.down then
        return
    end
    local sky, base = aloft(landing)
    local pad = if sky and base then pad_of(landing, base) else nil
    if not base or not pad then
        return
    end
    pulse_after(letter, timings.MARKING_PULSE_SECONDS)
    local route, flight = berths.serving(base, landing.placement)
    if route and flight then
        return
    end
    -- One that the lost console had laid at a spot has nothing more to say.
    for _, old in beacons(pad.gate) do
        if sim.timer.remaining({ scope = old, id = berths.TIMER, key = keeper.SPEAK }) then
            return
        end
        sim.entity.despawn({ entity = old })
    end
    sim.body.spawn({ plan = berths.BEACON, at = pad.gate, token = LAID .. letter })
end

local function speak_after(beacon: Handle, seconds: number): ()
    sim.timer.schedule({ scope = beacon, id = berths.TIMER, key = keeper.SPEAK, delay_seconds = seconds, payload = { serial = 0 } })
end

-- Whether this is a beacon of the keeper's, which then speaks at once.
function keeper.laid(beacon: Handle, token: string): boolean
    if string.sub(token, 1, #LAID) ~= LAID then
        return false
    end
    local letter = string.sub(token, #LAID + 1)
    local landing, at = kept[letter], beacon.tile
    local pad = if landing and at then pad_of(landing, at.instance) else nil
    if not landing or not at or not pad or pad.gate ~= at then
        sim.entity.despawn({ entity = beacon })
        return true
    end
    if landing.uncalled then
        landing.uncalled = nil
        warning.call(at, letter)
    end
    speak_after(beacon, timings.CUE_SECONDS)
    return true
end

-- Runs until the ship is down and the beacon taken away.
function keeper.speak(ev: TimerFirePayload): ()
    local beacon = ev.scope_entity
    local at = if beacon then beacon.tile else nil
    if not beacon or not at then
        return
    end
    for letter, landing in kept do
        local pad = pad_of(landing, at.instance)
        local left = sim.timer.remaining({ scope = "round", id = keeper.TIMER, key = letter })
        if pad and pad.gate == at and left and landing.warned and not landing.down then
            local hull = berths.hull_of(landing.ship, landing.grown)
            speak_after(beacon, timings.MARKING_PULSE_SECONDS)
            warning.mark(pad, hull, timings.MARKING_PULSE_SECONDS, left)
            -- A console lost later than this has started the blast itself.
            if left <= timings.LANDING_BLAST_SECONDS and left > timings.LANDING_BLAST_SECONDS - timings.MARKING_PULSE_SECONDS then
                blast.land(pad, hull)
            end
            return
        end
    end
    sim.entity.despawn({ entity = beacon })
end

-- Ends all of that at a place.
local function silence(pad: berths.Frame): ()
    blast.still(pad)
    for _, beacon in beacons(pad.gate) do
        sim.entity.despawn({ entity = beacon })
    end
end

local function order(landing: Landing, sky: MapInstance, base: MapInstance): ()
    local pad = pad_of(landing, base)
    -- Asked again should no answer come.
    arm(landing, timings.RETRY_SECONDS)
    if pad then
        crush.expect({
            pad = pad,
            hull = berths.hull_of(landing.ship, landing.grown),
            placement = landing.placement,
            site = landing.site,
            sender = landing.sender,
            sender_name = landing.sender_name,
        })
    end
    local request = if landing.spot and pad
        then landing_move.to_spot(sky, landing.placement, pad.gate, landing.pad.turns)
        else landing_move.to_site(sky, landing.placement, base, landing.site)
    local lay = berths.lies(sky, landing.placement)
    asked[landing.letter] = { request = request, landing = landing, lay = lay }
end

-- The people aboard come out, though nobody keeps the trip any more.
local function free(landing: Landing, gate: TileAddress): ()
    local pad = berths.lies(gate.instance, landing.placement)
    kept[landing.letter] = nil
    if pad and doors.release(doors.at(pad)) ~= "clear" and landing.tries < DOOR_TRIES then
        landing.tries += 1
        arm(landing, timings.DOOR_RETRY_SECONDS)
    end
end

local function landed(landing: Landing, base: MapInstance): ()
    local pad = berths.lies(base, landing.placement)
    if not pad then
        return
    end
    silence(pad)
    local panel = berths.panel_of(base, landing.placement)
    if panel then
        berths.set_away(panel, landing.spot)
    end
    landing.down, landing.tries = pad.gate, 0
    arm(landing, timings.BOLT_SECONDS)
end

-- Sends a ship home that lies away from its berths. The doors are shut on whoever
-- stands in them, as for any launch.
function keeper.send_home(panel: Handle, actor: Handle): boolean
    local hull, letter, home = berths.ship_of(panel)
    local at, mind = panel.tile, actor.mind
    local placement = if home then berths.placement(home) else nil
    if not hull or not letter or not home or not placement or not at or not berths.away(panel) then
        return false
    end
    local under_way = kept[letter]
    if under_way and under_way.leaving then
        return true
    end
    local lies = berths.lies(at.instance, placement)
    if not lies then
        return false
    end
    engines.play(engines.BEGIN, at)
    call.give(hull, lies, placement, true, timings.IGNITION_SECONDS)
    arm({
        letter = letter,
        placement = placement,
        ship = hull.ship,
        site = home,
        pad = plain(lies),
        home = home,
        home_pad = plain(lies),
        spot = false,
        warned = false,
        tries = 0,
        sender = if mind and mind.player then mind.player.key else nil,
        sender_name = if mind then mind.name else nil,
        crushed = {},
        leaving = 1,
        down = lies.gate,
    }, timings.IGNITION_SECONDS - timings.SEAL_SECONDS)
    return true
end

-- In the air it takes off like any ship, and at the end of that it is on its way
-- to a landing people are warned of. The engine knows where its berth is.
local function left(landing: Landing, base: MapInstance, sky: MapInstance): ()
    local lies = berths.lies(sky, landing.placement)
    local over = sim.chart.landing({
        instance = sky,
        placement = landing.placement,
        target = { map = base, site = landing.home },
    })
    if lies and over then
        local x, y, turns = berths.over(lies, over)
        landing.pad = { x = x, y = y, z = (over.height + lies.gate.z + 0.5) // 1, turns = turns }
        landing.home_pad = landing.pad
    end
    landing.leaving, landing.down = nil, nil
    course.takeoff(sky)
    arm(landing, timings.CUE_SECONDS + timings.TAKEOFF_SECONDS)
end

-- One look at the doors, and after the last one the launch.
local function leave(landing: Landing, look: number, gate: TileAddress): ()
    local lies = berths.lies(gate.instance, landing.placement)
    local sky, availability = ship_maps.of(landing.letter)
    if not lies then
        -- Gone though no answer came: it is up there, and flies home.
        if sky and berths.lies(sky, landing.placement) then
            left(landing, gate.instance, sky)
        else
            kept[landing.letter] = nil
        end
        return
    elseif not sky then
        ship_maps.install(landing.letter, gate, availability)
        arm(landing, timings.SKY_SECONDS)
        return
    end
    local wait = timings.SEAL_LOOKS[look]
    if wait then
        local leaves = doors.at(lies)
        doors.sweep(leaves, landing)
        doors.secure(leaves)
        landing.leaving = look + 1
        arm(landing, wait)
        return
    end
    landing.leaving = 1
    arm(landing, timings.RETRY_SECONDS)
    local fits = berths.ends(landing.letter, gate.instance)
    local request = landing_move.to_site(gate.instance, landing.placement, sky, ship_maps.SITE, fits)
    asked[landing.letter] = { request = request, landing = landing, lay = lies }
end

function keeper.fire(ev: TimerFirePayload): ()
    local landing = if ev.key then kept[ev.key] else nil
    if not landing then
        return
    elseif landing.down then
        if landing.leaving then
            leave(landing, landing.leaving, landing.down)
        else
            free(landing, landing.down)
        end
        return
    end
    local sky, over = aloft(landing)
    local base = over or berths.home(landing.home)
    local route: berths.Route? = nil
    local flight: berths.Flight? = nil
    if base then
        route, flight = berths.serving(base, landing.placement)
    end
    if not sky or not base then
        -- It is down. Without a console nobody but the keeper lets the people out,
        -- and the answer that says so can be lost.
        kept[landing.letter] = nil
        if base and not flight then
            landed(landing, base)
        end
        return
    elseif route and flight then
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
    local landing: Landing?, lay: berths.Frame? = nil, nil
    for letter, entry in asked do
        if entry.request == ev.request then
            landing, lay = entry.landing, entry.lay
            asked[letter] = nil
            break
        end
    end
    if not landing then
        return
    end
    local reason: string = if ev.reason then ev.reason else "unanswered"
    if ev.result == "done" then
        local map, gate = ev.map, landing.down
        local to = if map then berths.lies(map.instance, landing.placement) else nil
        if to and lay then
            aboard.carry(berths.hull_of(landing.ship, landing.grown), lay, to)
        end
        if map and landing.leaving and gate then
            left(landing, gate.instance, map.instance)
        elseif map then
            landed(landing, map.instance)
        end
    elseif landing.leaving then
        local lies = if landing.down then berths.lies(landing.down.instance, landing.placement) else nil
        if lies then
            doors.release(doors.at(lies))
        end
    elseif berths.PASSING[reason] and landing.tries < PASSING_TRIES then
        landing.tries += 1
        arm(landing, PASSING_SECONDS)
    else
        landing.tries = 0
        if landing.spot then
            -- That leaves the ship its berth, where people are warned first.
            local _, base = aloft(landing)
            local pad = if base then pad_of(landing, base) else nil
            if pad then
                silence(pad)
            end
            landing.spot, landing.warned = false, false
            landing.site, landing.pad = landing.home, landing.home_pad
        end
        arm(landing, timings.RETRY_SECONDS)
    end
end

return table.freeze(keeper)
