-- The maps ships fly on: one for each service, new for every trip. The map file
-- is maps/ship_flight.ron.
local ship_maps = {}

-- The durable name of a service's flight map ends in its letter.
ship_maps.PREFIX = "lunatic/tfs:ship_"
-- Where each ship lies there. What is built onto one in flight joins it, as far
-- as its site goes: no ship outgrows the berths it flies to.
local SITES = "flight_"
-- Written when a flight map can take a ship, with the seconds it took.
ship_maps.READY_KIND = "lunatic/tfs:ship_map_ready"
local SOURCE = "ship_flight"
-- The sky over a world, without its ground (docs/gamemodes/skies.md "Aloft").
local ALOFT = "aloft"
-- An install that has not answered by then is asked for again.
local ANSWER_SECONDS = 10

type Install = { request: RequestId, asked_tick: number }

-- The engine settles one install at a time.
local pending: Install? = nil

function ship_maps.site(ship: string): string
    return SITES .. ship
end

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

-- Gives up a flight map its ship has left, with the snow and litter that stayed on
-- it, so that nothing piles up over a round. It is kept while anybody is there.
function ship_maps.retire(letter: string): ()
    if ship_maps.of(letter) then
        sim.maps.release({ map = ship_maps.PREFIX .. letter })
    end
end

function ship_maps.answered(ev: MapsInstantiateDonePayload): ()
    local asked = pending
    if not asked or asked.request ~= ev.request then
        return
    end
    pending = nil
    if ev.result == "done" then
        sim.ledger.record({
            kind = ship_maps.READY_KIND,
            fields = { logical = ev.logical, seconds = (sim.tick() - asked.asked_tick) / sim.ticks(1) },
        })
    end
end

return table.freeze(ship_maps)
