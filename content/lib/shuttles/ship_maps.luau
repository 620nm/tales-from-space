-- Each service flies on its own map. The opening arrivals service retains its
-- map for the empty return. The map file is maps/ship_flight.ron.
local ship_maps = {}

-- The durable name of a service's flight map ends in its letter.
ship_maps.PREFIX = "lunatic/tfs:ship_"
-- Where a ship lies there. What is built onto it in flight joins it.
ship_maps.SITE = "flight"
-- Written when a flight map can take a ship, with the seconds it took.
ship_maps.READY_KIND = "lunatic/tfs:ship_map_ready"
local SOURCE = "ship_flight"
-- The sky over a world, without its ground (docs/gamemodes/skies.md "Aloft").
local ALOFT = "aloft"
-- An install that has not answered by then is asked for again.
local ANSWER_SECONDS = 10

type Install = { request: RequestId, asked_tick: number, letter: string }
export type Availability = "ready" | "not_ready" | "missing"

-- The engine settles one install at a time.
local pending: Install? = nil

-- The services whose world has no sky aloft for a ship, and when that was told.
local skyless: { [string]: number } = {}

local function lately(tick: number?): boolean
    return tick ~= nil and sim.tick() - tick < sim.ticks(ANSWER_SECONDS)
end

-- Whether this world has no sky to fly in, as far as the last answer says.
function ship_maps.skyless(letter: string): boolean
    return skyless[letter] ~= nil
end

local function corner(letter: string): TileAddress?
    return sim.map_tile(ship_maps.PREFIX .. letter, 0, 0, 0)
end

-- The service's flight map and the result of its one corner lookup.
function ship_maps.of(letter: string): (MapInstance?, Availability)
    local at = corner(letter)
    if not at then
        return nil, "missing"
    end
    local instance = at.instance
    if instance.ready then
        return instance, "ready"
    end
    return nil, "not_ready"
end

-- Asks after a missing lookup unless a pending install or skyless backoff blocks it.
function ship_maps.install(letter: string, at: TileAddress, availability: Availability): ()
    if
        availability ~= "missing"
        or lately(if pending then pending.asked_tick else nil)
        or lately(skyless[letter])
    then
        return
    end
    local request = sim.maps.instantiate({
        source = SOURCE,
        logical = ship_maps.PREFIX .. letter,
        environment = { like = at, variant = ALOFT },
    })
    pending = { request = request, asked_tick = sim.tick(), letter = letter }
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
    skyless[asked.letter] = if ev.reason == "environment" then sim.tick() else nil
    if ev.result == "done" then
        sim.ledger.record({
            kind = ship_maps.READY_KIND,
            fields = { logical = ev.logical, seconds = (sim.tick() - asked.asked_tick) / sim.ticks(1) },
        })
    end
end

return table.freeze(ship_maps)
