-- A lobby cohort boards the arrivals ship before its console starts the trip.
-- Late joiners use the deck until the scheduled ship heads back.
local breathing = require("@lib/breathing")
local seats = require("@lib/seats")
local berths = require("@lib/shuttles/berths")
local tile_key = require("@lib/tile_key")

local arrivals = {}

export type OnDeck = (at: TileAddress) -> boolean?
type Harness = { seat: EntityRef, x: number, y: number }
type Boarding = {
    map: MapInstance,
    free: { Harness },
    reserved: { [string]: { seat: EntityRef, rider: Mind } },
}

local PLACEMENT = "arrivals"

-- The engine stages every round.spawn answer before creating any bodies.
-- Each allocation attempt starts a fresh list. Only player.join.done fastens a rider.
local boarding: Boarding? = nil

-- A berth can provide solid ground under a hole in the deck. That ground
-- stays behind when the ship moves.
local function has_deck(at: TileAddress): boolean
    return sim.has_component(at, "station_base")
        or sim.has_component(at, "catwalk")
        or sim.has_component(at, "lattice")
end

local function free_seats(frame: berths.Frame): { Harness }?
    local hull = berths.largest("a")
    local center = berths.middle(hull, frame)
    local free: { Harness } = {}
    if not center then
        return free
    end
    local circle: QueryShape = { circle = { center = center, radius = berths.reach(hull) } }
    local bodies = sim.query.things({
        shape = circle,
        filter = { placement = "placed", kind = "body" },
    })
    if bodies.cut_short or bodies.next_cursor then
        return nil
    end
    local chairs = sim.query.things({
        shape = circle,
        filter = { placement = "placed", prototype = "shuttle_seat" },
    })
    if chairs.cut_short or chairs.next_cursor then
        return nil
    end
    local taken: { [string]: boolean } = {}
    for _, body in bodies.rows do
        local at = body.tile
        if at then
            taken[tile_key.of(at)] = true
        end
    end
    for _, seat in chairs.rows do
        local at = seat.tile
        if not at or seat.fastened_body or seat.state == seats.OCCUPIED then
            continue
        end
        local key = tile_key.of(at)
        if taken[key] or not berths.owns(PLACEMENT, hull, frame, at) then
            continue
        end
        local tile = sim.tile_state(at)
        if tile and tile.walkable and has_deck(at) and breathing.is_fit(sim.matter_read(at.matter)) then
            taken[key] = true
            free[#free + 1] = { seat = seat:ref(), x = at.x, y = at.y }
        end
    end
    -- Assign from the eastmost column, south to north. Tile order already
    -- selected the newest available harness where two share a tile.
    table.sort(free, function(a: Harness, b: Harness): boolean
        return if a.x ~= b.x then a.x < b.x else a.y < b.y
    end)
    return free
end

function arrivals.reset_cohort(): ()
    boarding = nil
end

-- A complete survey returns nil for no service or zero for a full ship.
-- An interrupted survey makes neither ground nor harnesses available.
function arrivals.cohort_capacity(join: MapInstance?): (number?, boolean)
    local frame = if join then berths.lies(join, PLACEMENT) else nil
    if not join or not frame then
        return nil, true
    end
    local scheduled = berths.scheduled_service(join, PLACEMENT)
    if not scheduled then
        return nil, scheduled ~= nil
    end
    local free = free_seats(frame)
    if not free then
        return nil, false
    end
    boarding = { map = join, free = free, reserved = {} }
    return #free, true
end

-- A ship with no seat left still owns the spawn decision.
function arrivals.cohort_seat(join: MapInstance?, rider: Mind?): (TileAddress?, boolean)
    local plan = boarding
    if not plan or plan.map ~= join then
        return nil, false
    end
    if not rider then
        return nil, true
    end
    local harness = table.remove(plan.free)
    local seat = if harness then sim.resolve(harness.seat) else nil
    local at = if seat then seat.tile else nil
    if harness and at then
        plan.reserved[tile_key.of(at)] = { seat = harness.seat, rider = rider }
    end
    return at, true
end

function arrivals.buckle(body: Handle): ()
    local plan = boarding
    local at = if plan then body.tile else nil
    if not plan or not at then
        return
    end
    local key = tile_key.of(at)
    local reservation = plan.reserved[key]
    if reservation and reservation.rider ~= body.mind then
        return
    end
    plan.reserved[key] = nil
    -- A cohort made up entirely of station hosts has no harness claims.
    if next(plan.reserved) == nil then
        boarding = nil
    end
    local seat = if reservation then sim.resolve(reservation.seat) else nil
    if seat then
        seats.buckle(body, body, seat)
    end
end

-- A pending first-spawn survey can leave the apron without a flight or a
-- shift tick. Neither is evidence that the service is absent.
function arrivals.deck(join: MapInstance?, pending: boolean): (OnDeck?, boolean)
    if pending then
        return nil, false
    end
    if not join then
        return nil, true
    end
    local route, flight, surveyed = berths.serving(join, PLACEMENT)
    if not route or not flight then
        return nil, surveyed
    end
    -- Only the inbound leg and its stay at the station take late arrivals.
    if not flight.shift_tick or flight.target ~= "apron" then
        return nil, true
    end
    local frame = berths.deck(route, flight)
    if not frame then
        return nil, true
    end
    local hull = berths.hull(flight)
    return function(at: TileAddress): boolean?
        if not berths.owns(PLACEMENT, hull, frame, at) or not has_deck(at) then
            return false
        end
        -- A seated or prone rider can share a walkable tile with the marker.
        local bodies = sim.query.things({
            center = at,
            shape = { circle = { radius = 0 } },
            filter = { placement = "placed", kind = "body" },
            mode = "any",
        })
        return if bodies.any == nil then nil else not bodies.any
    end, true
end

return table.freeze(arrivals)
