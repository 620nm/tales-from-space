-- Who and what leaves a ship in the air. Over a world it lands on the highest
-- thing under it, a roof included, hurt by the height; in space it drifts off
-- from the station's outside. Nobody stays on the empty margin of a ship's map:
-- whoever finds no room is set down at the ship's own terminal, and a loose
-- thing that finds none there either is gone.
--
-- tg pulls what is off the hull astern until it leaves the transit turfs, and
-- drops it on a random space tile. Ours starts at the edge of the station: the
-- engine sets nothing down where there is no floor (tgstation/code/datums/
-- components/shuttle_cling.dm:99-138,
-- tgstation/code/game/turfs/open/space/transit.dm:36-81).
-- NOT PORTED: hanging on beside something solid (shuttle_cling.dm:119-138). The
-- tile beside our hulls is already the way out.
local berths = require("@lib/shuttles/berths")
local fall = require("@lib/fall")
local ship_maps = require("@lib/shuttles/ship_maps")
local spots = require("@lib/shuttles/spots")

local overboard = {}
overboard.TIMER = "lunatic/tfs:overboard"
-- On whoever is not down yet. The sweep asks for them again until they are.
overboard.TAG = "lunatic/tfs:falling"
overboard.SWEEP = "lunatic/tfs:overboard_unlanded"
overboard.SWEEP_SECONDS = 1
-- One a page: a look for room where there is none is long.
overboard.SWEEP_PAGE_SIZE = 1
overboard.SWEEP_PAGES = 2
overboard.LEDGER_KIND = "lunatic/tfs:overboard"
overboard.FIELD = "lunatic/tfs:overboard_drop"
overboard.SCHEMA = {
    kind = "record",
    fields = {
        service = "str",
        map = "str?",
        x = "int",
        y = "int",
        top = "float",
        away = "str",
        lost = "bool",
        towed = "bool",
        tries = "int",
        asked = "int",
    },
}
-- A timer fires a tick after it is set.
local CUE_SECONDS = 0.05
-- An order and its answer take less.
local ANSWER_TICKS = 2
-- Room is looked for up to NEAR_TILES round the tile under the ship, then as
-- far round the terminal. Every second round after that looks at one ring
-- farther out, up to FAR_TILES, and the others near by again.
local NEAR_TILES = 4
local FAR_TILES = 14
-- A tile every 0.2 s (`not_clinging_move_delay`, shuttle_cling.dm:28), as the
-- impulse that gives it to the 80 kg of a body and the 1 kg of a loose item.
-- Whatever has more mass goes slower, and what has none is only set outside.
local DRIFT_BODY_NS = 400
local DRIFT_THING_NS = 5
-- Astern of a ship, by the quarter turns of its bow from north.
local ASTERN: { [number]: string } = { [0] = "south", "west", "north", "east" }
table.freeze(ASTERN)
-- A ghost goes where it likes.
local GHOSTS: { [string]: boolean } = { observer = true, room_observer = true }
table.freeze(GHOSTS)

-- Where something is bound: a column of a map, and the height it comes from in
-- levels of that map. Without a `map` it is the one with the service's berths.
type Drop = {
    service: string,
    map: string?,
    x: number,
    y: number,
    top: number,
    bottom: number?,
    away: string,
    lost: boolean,
    -- Perhaps still on the deck, but dragged after whoever left: it goes with
    -- them at the first try, and stays aboard if that finds no room.
    towed: boolean,
    tries: number,
    asked: number,
}

-- How it ends: down below, off into space, at the terminal, or not at all.
type Fate = "fell" | "adrift" | "terminal" | "gone"

local function service_of(at: TileAddress): string?
    local logical, prefix = at.instance.logical, ship_maps.PREFIX
    return if logical and string.sub(logical, 1, #prefix) == prefix then string.sub(logical, #prefix + 1) else nil
end

local function home(service: string): TileAddress?
    local instance = berths.home("apron_" .. service)
    return if instance then instance:tile(0, 0) else nil
end

-- Only what is on a ship's map can go overboard, and only if there is a map to
-- come down on. The engine moves nothing.
function overboard.answer(ev: MapEdgePayload): { leave: boolean }
    local body = sim.body.read(ev.entity)
    local service = service_of(ev.at)
    local below = if service then home(service) else nil
    return { leave = below ~= nil and not (body and GHOSTS[body.plan]) }
end

-- Where a way out of the ship lies over the map of its berths, and how many
-- quarter turns the ship makes there. A ship nobody has laid over it, the
-- moment it has landed, stands at its pad.
local function over_home(at: TileAddress, corner: TileAddress, service: string): (number, number, number, number)
    local pose = sim.chart.pose({ guest = at.instance })
    if pose then
        local turns = (pose.heading // 90) % 4
        local x, y = at.x + 0.5, at.y + 0.5
        for _ = 1, turns do
            x, y = -y, x
        end
        return (pose.x + x) // 1, (pose.y + y) // 1, pose.height + at.z, turns
    end
    local route = berths.landed(corner, "apron_" .. service)
    local flight = if route then berths.flight(route) else nil
    local pad = if route and flight then berths.pad(route, flight, "apron") else nil
    local gate = if pad then pad.gate else corner
    return gate.x, gate.y, gate.z + at.z, 0
end

local function send(thing: Handle, drop: Drop): ()
    sim.field.set({ entity = thing, key = overboard.FIELD, value = drop })
    sim.tag.add({ entity = thing, tag = overboard.TAG })
    sim.timer.schedule({ scope = thing, id = overboard.TIMER, delay_seconds = CUE_SECONDS })
end

local function done(thing: Handle): ()
    sim.field.clear({ entity = thing, key = overboard.FIELD })
    sim.tag.remove({ entity = thing, tag = overboard.TAG })
end

function overboard.gone(ev: MapEdgeDonePayload): ()
    local service = if ev.left then service_of(ev.at) else nil
    local corner = if service then home(service) else nil
    local extent = if corner then sim.map_extent(corner) else nil
    local here = sim.tile_state(ev.at)
    if not service or not corner or not extent then
        return
    end
    local x, y, top, turns = over_home(ev.at, corner, service)
    local drop: Drop = {
        service = service,
        -- Beyond the edge of the map below, the nearest of its ground.
        x = math.clamp(x, 0, extent.width - 1),
        y = math.clamp(y, 0, extent.height - 1),
        top = top,
        away = ASTERN[turns],
        lost = here ~= nil and here.gravity <= 0,
        towed = false,
        tries = 0,
        asked = 0,
    }
    local under = ev.under
    if under and ev.drop and under.instance.logical and under.instance ~= corner.instance then
        -- Another ship, or a lower deck of this one.
        drop.map, drop.x, drop.y, drop.top = under.instance.logical, under.x, under.y, under.z + ev.drop
    end
    send(ev.entity, drop)
    -- What someone tows goes with them.
    local towed = ev.entity.pulling
    local towed_at = if towed then towed.tile else nil
    if towed and towed_at and towed_at.instance == ev.at.instance then
        drop.towed = true
        send(towed, drop)
    end
end

local function record(thing: Handle, drop: Drop, fate: Fate, at: TileAddress, levels: number): ()
    local corner = home(drop.service)
    local route = if corner then berths.landed(corner, "apron_" .. drop.service) else nil
    local flight = if route then berths.flight(route) else nil
    sim.ledger.record({
        kind = overboard.LEDGER_KIND,
        fields = {
            who = thing,
            mind = thing.mind,
            ship = if flight then berths.hull(flight).ship else nil,
            placement = berths.placement("apron_" .. drop.service) or drop.service,
            fate = fate,
            x = at.x,
            y = at.y,
            z = at.z,
            levels = levels,
        },
    })
end

-- The rings that a try looks at.
local function rings(tries: number): (number, number)
    local round = tries // 2
    if round % 2 == 0 then
        return 0, NEAR_TILES
    end
    local ring = NEAR_TILES + 1 + (round // 2) % (FAR_TILES - NEAR_TILES)
    return ring, ring
end

-- A free tile by the terminal's console, or the other one if that is lost.
local function at_terminal(drop: Drop): TileAddress?
    local corner = home(drop.service)
    local route = if corner then berths.landed(corner, "apron_" .. drop.service) else nil
    local console = if route then berths.dock(route, "terminal") or route.ground else nil
    local at = (if console then console.tile else nil) or corner
    if not at then
        return nil
    end
    local from, to = rings(drop.tries)
    return spots.nearest(at, { x = at.x, y = at.y, top = at.z, bottom = at.z }, from, to)
end

local function below(drop: Drop): TileAddress?
    local map = if drop.map then sim.map_tile(drop.map, 0, 0, 0) else home(drop.service)
    local from, to = rings(drop.tries)
    return if map then spots.nearest(map, drop, from, to) else nil
end

local function outside(drop: Drop): TileAddress?
    local map = home(drop.service)
    local extent = if map then sim.map_extent(map) else nil
    if not map or not extent then
        return nil
    end
    local from, to = rings(drop.tries)
    local column = { x = drop.x, y = drop.y, top = extent.lowest + extent.depth - 1 }
    return spots.nearest(map, column, from, to, drop.away)
end

-- What holds a loose thing that has nowhere to go falls by itself.
local function lose(thing: Handle, at: TileAddress, drop: Drop): ()
    for _, held in thing.contents or {} do
        local own = table.clone(drop)
        own.tries, own.towed = 0, false
        send(held, own)
    end
    record(thing, drop, "gone", at, 0)
    done(thing)
    sim.entity.despawn({ entity = thing, contents = "release" })
end

-- One try, for the place below and for the terminal in turn. A person is tried
-- again for as long as it takes, a loose thing once at each.
local function try(thing: Handle): ()
    local drop: Drop? = sim.field.get(thing, overboard.FIELD)
    local at = thing.tile
    local here = if at then sim.tile_state(at) else nil
    local dragged = drop ~= nil and drop.towed and drop.tries == 0
    if not drop or not at or not here or (here.walkable and not dragged) or not service_of(at) then
        -- Picked up, back on the deck or already below.
        done(thing)
        return
    elseif sim.tick() - drop.asked < ANSWER_TICKS then
        return
    end
    local ending = drop.tries % 2 == 1
    local fate: Fate = if ending then "terminal" elseif drop.lost then "adrift" else "fell"
    local to = if ending then at_terminal(drop) elseif drop.lost then outside(drop) else below(drop)
    if ending and not to and not sim.body.read(thing) then
        lose(thing, at, drop)
        return
    end
    sim.field.patch({
        entity = thing,
        key = overboard.FIELD,
        fields = { tries = drop.tries + 1, asked = sim.tick() },
    })
    if to then
        sim.entity.transfer({ entity = thing, to = to, reason = "overboard", token = fate })
    end
end

function overboard.fire(ev: TimerFirePayload): ()
    if ev.scope_entity then
        try(ev.scope_entity)
    end
end

function overboard.page(ev: SweepPagePayload): ()
    for _, thing in ev.entities do
        try(thing)
    end
end

function overboard.arrived(ev: EntityTransferDonePayload): ()
    local to = ev.to
    if ev.result ~= "done" or not to then
        return
    end
    local thing = ev.entity
    local drop: Drop? = sim.field.get(thing, overboard.FIELD)
    if not drop then
        return
    end
    done(thing)
    local fate: Fate = ev.token
    local levels = if fate == "fell" then math.max(drop.top - to.z, 0) else 0
    record(thing, drop, fate, to, levels)
    if fate == "fell" then
        fall.strike(thing, to, levels)
    elseif fate == "adrift" then
        local way = spots.way_off(to, drop.away)
        if way then
            sim.entity.step({ entity = thing, direction = way.word })
            sim.force.directed({
                target = thing,
                direction_x = way.x,
                direction_y = way.y,
                strength = if sim.body.read(thing) then DRIFT_BODY_NS else DRIFT_THING_NS,
            })
        end
    end
end

return table.freeze(overboard)
