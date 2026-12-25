-- The maps ships fly on: one for each service, empty while its ship is at a
-- berth. The map file is maps/ship_flight.ron.
local ship_maps = {}

-- The durable name of a service's flight map ends in its letter.
ship_maps.PREFIX = "lunatic/tfs:ship_"
ship_maps.SITE = "flight"
-- The reference of that site: the tile a ship's gate stands on, its bow north.
ship_maps.GATE_X, ship_maps.GATE_Y = 14, 10
local SOURCE = "ship_flight"
-- The sky over a world, without its ground (docs/gamemodes/skies.md "Aloft").
local ALOFT = "aloft"
-- An install that has not answered by then is asked for again.
local ANSWER_SECONDS = 10

type Install = { request: RequestId, asked_tick: number }

-- The engine settles one install at a time.
local pending: Install? = nil

local function corner(letter: string): TileAddress?
    return sim.map_tile(ship_maps.PREFIX .. letter, 0, 0, 0)
end

-- The service's flight map, once it can take a ship.
function ship_maps.of(letter: string): MapInstance?
    local at = corner(letter)
    return if at and at.instance.ready then at.instance else nil
end

-- Asks for the flight map of a service whose berths are on the map of `at`.
-- Safe to ask again: it does nothing while any install is under way.
function ship_maps.install(letter: string, at: TileAddress): ()
    local waiting = pending
    if corner(letter) or (waiting and sim.tick() - waiting.asked_tick < sim.ticks(ANSWER_SECONDS)) then
        return
    end
    local request = sim.maps.instantiate({
        source = SOURCE,
        logical = ship_maps.PREFIX .. letter,
        environment = { like = at, variant = ALOFT },
    })
    pending = { request = request, asked_tick = sim.tick() }
end

function ship_maps.answered(ev: MapsInstantiateDonePayload): ()
    if pending and pending.request == ev.request then
        pending = nil
    end
end

return table.freeze(ship_maps)
