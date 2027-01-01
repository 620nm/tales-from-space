-- What a ship does to whoever and whatever it comes down on. The engine pushes
-- them out from under the hull and reports each; this decides who dies.
-- tgstation/code/modules/shuttle/mobile_port/shuttle_move_callbacks.dm:20-46.
local areas = require("@lib/areas")
local berths = require("@lib/shuttles/berths")
local body_ops = require("@lib/body_ops")
local timings = require("@lib/shuttles/timings")

local crush = {}
crush.LEDGER_KIND = "lunatic/tfs:crushed"
crush.MESSAGES = "lunatic/tfs:lib.shuttle.crushed_"
crush.SHIPS = table.freeze({ "courier", "liner", "tanker" })
crush.TIMER = "lunatic/tfs:landing_crush"
-- What a landing takes: people and loose things are pushed aside, and whatever
-- is built on the pad is torn down. With `built = "refuse"` a single floor
-- tile, wall or anchored locker keeps the ship in the air instead.
local OCCUPANTS: RegionOccupants = "displace"
local BUILT: RegionBuilt = "clear"
crush.OCCUPANTS = OCCUPANTS
-- Loose items a landing pushes aside. It destroys the rest of a heap, so no heap
-- keeps a ship up or spares who stands in it.
crush.PUSH_LIMIT = 250
crush.BUILT = BUILT
local CAUSE = "crushed"
local SOUND = "gib"
local HEARD_TILES = 7

-- A landing that kills: how the ship comes to lie, and whom its rows name.
export type Blow = {
    read pad: berths.Frame,
    read hull: berths.Hull,
    read placement: string,
    read site: string,
    read sender: string?,
    read sender_name: string?,
}

-- The landings of ships whose console is gone (keeper.luau), by placement, each
-- with the last tick it may still hit someone.
local expected: { [string]: { blow: Blow, last_tick: number } } = {}

-- What a hull does right now is told just before or just after its move is, and
-- people out of a locker die a moment later.
function crush.expect(blow: Blow): ()
    expected[blow.placement] = { blow = blow, last_tick = sim.tick() + sim.ticks(timings.CUE_SECONDS) + 2 }
end

local function due(placement: string): Blow?
    local entry = expected[placement]
    return if entry and sim.tick() <= entry.last_tick then entry.blow else nil
end

local function blow_of(route: berths.Route?, flight: berths.Flight?): Blow?
    local pad = if route and flight then berths.pad(route, flight, flight.target) else nil
    if not route or not flight or not pad then
        return nil
    end
    return {
        pad = pad,
        hull = berths.hull(flight),
        placement = route.placement,
        site = berths.destination(route, flight.target),
        sender = flight.sender,
        sender_name = flight.sender_name,
    }
end

-- The landing of this ship on the map of `at` now. The engine says what it
-- covered: a ship that people built onto is not the shape it was drawn with.
local function hitting(at: TileAddress, placement: string): Blow?
    local kept = blow_of(berths.landing(at, placement))
    local blow = kept or due(placement)
    return if blow and blow.pad.gate.instance == at.instance then blow else nil
end

-- Whoever ordered the trip, if they are still in the round.
function crush.sender(order: { read sender: string? }): Mind?
    if order.sender then
        for _, mind in sim.query.minds() do
            local player = mind.player
            if player and player.key == order.sender then
                return mind
            end
        end
    end
    return nil
end

-- The body lies at `at`, which is inside a wall when the pad is walled to its
-- edge. Its remains go to the first open tile beside it that is not under the
-- ship.
local function resting_place(at: TileAddress, pad: berths.Frame, hull: berths.Hull): TileAddress
    local here = sim.tile_state(at)
    if here and here.walkable then
        return at
    end
    for dy = -1, 1 do
        for dx = -1, 1 do
            local tile = sim.map_tile(at, at.x + dx, at.y + dy, at.z)
            local state = if tile and not berths.under(hull, pad, tile) then sim.tile_state(tile) else nil
            if tile and state and state.walkable then
                return tile
            end
        end
    end
    return at
end

local function kill(body: Handle, at: TileAddress, blow: Blow): ()
    local hull = blow.hull
    local mind = body.mind
    sim.message.broadcast({
        at = at,
        radius = HEARD_TILES,
        message = sim.msg(crush.MESSAGES .. hull.ship, {
            name = if mind then mind.name else body.name or body.prototype or "",
        }),
    })
    sim.ledger.record({
        kind = crush.LEDGER_KIND,
        fields = {
            body = body,
            mind = mind,
            ship = hull.ship,
            placement = blow.placement,
            site = blow.site,
            sent_by = crush.sender(blow),
            sender_name = blow.sender_name,
            area = areas.name(at),
        },
    })
    body_ops.gib(body, {
        cause = CAUSE,
        site = resting_place(at, blow.pad, hull),
        blood = true,
        sound = SOUND,
        parts_only = true,
        epitaph = "lunatic/tfs:afterlife.crushed_" .. hull.ship,
    })
end

-- A locker nobody bolted down is pushed aside whole. It is wrecked where it
-- lies, and what it held is left there. Each person inside dies a moment later
-- in an event of their own: one event cannot carry the remains of several.
local function wreck(thing: Handle, blow: Blow): ()
    for _, held in thing.contents or {} do
        if sim.body.read(held) then
            sim.timer.schedule({
                scope = held,
                id = crush.TIMER,
                key = blow.placement,
                delay_seconds = timings.CUE_SECONDS,
            })
        end
    end
    sim.entity.despawn({ entity = thing, contents = "release" })
end

-- One event for each thing pushed out from under a hull. A thing that only stood in the
-- clearance beside the hull is not covered, and unharmed.
function crush.displaced(ev: MapsRegionDisplacedPayload): ()
    -- Most of a heap is items, which come to no harm.
    if ev.entity.kind == "item" and not sim.body.read(ev.entity) then
        return
    end
    -- Only a landing is announced, so only a landing kills. What a launch
    -- meets on its way up is pushed aside.
    local blow = if ev.covered then hitting(ev.from, ev.placement) else nil
    if not blow then
        return
    elseif sim.body.read(ev.entity) then
        kill(ev.entity, ev.at, blow)
    else
        wreck(ev.entity, blow)
    end
end

function crush.fire(ev: TimerFirePayload): ()
    local body, placement = ev.scope_entity, ev.key
    local at = if body then body.site else nil
    if not body or not at or not placement then
        return
    end
    local route, flight = berths.serving(at.instance, placement)
    local blow = blow_of(route, flight) or due(placement)
    if blow then
        kill(body, at, blow)
    end
end

return table.freeze(crush)
