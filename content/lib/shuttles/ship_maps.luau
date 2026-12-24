-- The map of its own that a ship flies on. A route whose ship has none flies
-- through the transit site of the map its berths are on.
local ship_maps = {}

-- The durable name of a service's flight map ends in its letter.
ship_maps.PREFIX = "lunatic/tfs:ship_"

function ship_maps.of(letter: string): MapInstance?
    local corner = sim.map_tile(ship_maps.PREFIX .. letter, 0, 0, 0)
    return if corner then corner.instance else nil
end

return table.freeze(ship_maps)
