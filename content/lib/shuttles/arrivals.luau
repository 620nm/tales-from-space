-- A lobby cohort boards the arrivals ship before its console starts the trip.
-- Late joiners use the deck until the scheduled ship heads back.
local breathing = require("@lib/breathing")
local seats = require("@lib/seats")
local berths = require("@lib/shuttles/berths")
local tile_key = require("@lib/tile_key")

local arrivals = {}

export type OnDeck = (at: TileAddress) -> boolean
type Boarding = {
    map: MapInstance,
    free: { EntityRef },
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

local function free_seats(frame: berths.Frame): { EntityRef }
    local hull = berths.largest("a")
    local center = berths.middle(hull, frame)
    local free: { EntityRef } = {}
    if not center then
        return free
    end
    local reach = berths.reach(hull)
    local taken: { [string]: boolean } = {}
    for _, body in sim.query.range(center, reach, { kind = "body" }) do
        local at = body.tile
        if at then
            taken[tile_key.of(at)] = true
        end
    end
    for _, seat in sim.query.range(center, reach, { prototype = "shuttle_seat" }) do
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
            free[#free + 1] = seat:ref()
        end
    end
    return free
end

function arrivals.reset_cohort(): ()
    boarding = nil
end

-- Nil means the map has no arrivals ship. Zero means the ship has no room.
function arrivals.cohort_capacity(join: MapInstance?): number?
    local frame = if join then berths.lies(join, PLACEMENT) else nil
    if not join or not frame or not berths.scheduled_service(join, PLACEMENT) then
        return nil
    end
    local free = free_seats(frame)
    boarding = { map = join, free = free, reserved = {} }
    return #free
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
    local ref = table.remove(plan.free)
    local seat = if ref then sim.resolve(ref) else nil
    local at = if seat then seat.tile else nil
    if ref and at then
        plan.reserved[tile_key.of(at)] = { seat = ref, rider = rider }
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

-- Only the inbound leg and its stay at the station take scheduled arrivals.
function arrivals.deck(): OnDeck?
    local join = sim.join_instance()
    if not join then
        return nil
    end
    local route, flight = berths.serving(join, PLACEMENT)
    if not route or not flight then
        return nil
    end
    if not flight.shift_tick or flight.target ~= "apron" then
        return nil
    end
    local frame = berths.deck(route, flight)
    if not frame then
        return nil
    end
    local hull = berths.hull(flight)
    return function(at: TileAddress): boolean
        -- A seated or prone rider can share a walkable tile with the marker.
        return berths.owns(PLACEMENT, hull, frame, at) and has_deck(at)
            and #sim.query.range(at, 0, { kind = "body" }) == 0
    end
end

return table.freeze(arrivals)
