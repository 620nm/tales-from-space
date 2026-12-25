-- What a ship does to whoever and whatever it comes down on. The engine pushes
-- them out from under the hull and reports each; this decides who dies.
-- tgstation/code/modules/shuttle/mobile_port/shuttle_move_callbacks.dm:20-46.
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
crush.BUILT = BUILT
local CAUSE = "crushed"
local SOUND = "gib"
local HEARD_TILES = 7

-- Whoever ordered the trip, if they are still in the round.
function crush.sender(flight: berths.Flight): Mind?
    if flight.sender then
        for _, mind in sim.query.minds() do
            local player = mind.player
            if player and player.key == flight.sender then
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

local function kill(body: Handle, at: TileAddress, route: berths.Route, flight: berths.Flight): ()
    local pad = berths.pad(route, flight, flight.target)
    if not pad then
        return
    end
    local hull = berths.hull(flight)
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
            placement = route.placement,
            site = berths.destination(route, flight.target),
            sent_by = crush.sender(flight),
            sender_name = flight.sender_name,
        },
    })
    body_ops.gib(body, {
        cause = CAUSE,
        site = resting_place(at, pad, hull),
        blood = true,
        sound = SOUND,
        parts_only = true,
    })
end

-- A locker nobody bolted down is pushed aside whole. It is wrecked where it
-- lies, and what it held is left there. Each person inside dies a moment later
-- in an event of their own: one event cannot carry the remains of several.
local function wreck(thing: Handle, route: berths.Route): ()
    for _, held in thing.contents or {} do
        if sim.body.read(held) then
            sim.timer.schedule({
                scope = held,
                id = crush.TIMER,
                key = route.placement,
                delay_seconds = timings.CUE_SECONDS,
            })
        end
    end
    sim.entity.despawn({ entity = thing, contents = "release" })
end

-- One event for each thing pushed out from under a hull. A thing that only stood in the
-- clearance beside the hull is not covered, and unharmed.
function crush.displaced(ev: MapsRegionDisplacedPayload): ()
    -- Only a landing is announced, so only a landing kills. What a launch
    -- meets on its way up is pushed aside.
    local route, flight = nil, nil
    if ev.covered then
        route, flight = berths.struck(ev.from)
    end
    if not route or not flight then
        return
    elseif sim.body.read(ev.entity) then
        kill(ev.entity, ev.at, route, flight)
    elseif ev.entity.kind ~= "item" then
        wreck(ev.entity, route)
    end
end

function crush.fire(ev: TimerFirePayload): ()
    local body = ev.scope_entity
    local at = if body then body.site else nil
    local route = if at and ev.key then berths.serving(at.instance, ev.key) else nil
    local flight = if route then berths.flight(route) else nil
    if body and at and route and flight then
        kill(body, at, route, flight)
    end
end

return table.freeze(crush)
