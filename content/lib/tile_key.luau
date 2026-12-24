-- A string that names one tile among all live maps, for a table keyed by tile.
-- Two maps can share plane-absolute coordinates, so those alone are not enough.
local tile_key = {}

local maps: { MapInstance } = {}

-- Maps are numbered as they are first asked about, in the order of the round.
local function number_of(map: MapInstance): number
    local known = table.find(maps, map)
    if known then
        return known
    end
    maps[#maps + 1] = map
    return #maps
end

function tile_key.of(at: TileAddress): string
    return number_of(at.instance) .. ":" .. at.x .. ":" .. at.y .. ":" .. at.z
end

return table.freeze(tile_key)
