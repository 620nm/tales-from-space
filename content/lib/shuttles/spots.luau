-- Where something that leaves a ship can come to rest on a map below it.
local spots = {}

export type Way = { read word: string, read x: number, read y: number }
local WAYS: { Way } = {
    { word = "south", x = 0, y = 1 },
    { word = "west", x = -1, y = 0 },
    { word = "north", x = 0, y = -1 },
    { word = "east", x = 1, y = 0 },
}
table.freeze(WAYS)

-- A column of a map, and the heights above and below which nothing in it counts.
export type Column = { read x: number, read y: number, read top: number, read bottom: number? }

local function blocks(at: TileAddress): boolean
    local solid = sim.solid_at(at, "walk")
    return solid ~= nil and solid.blocking
end

-- The highest tile in a column at or below `top` that would stop a fall. A
-- floor with something solid on it is not walkable, but nobody falls past it.
local function ground(map: TileAddress, x: number, y: number, top: number, lowest: number): TileAddress?
    for z = top, lowest, -1 do
        local tile = sim.map_tile(map, x, y, z)
        local state = if tile then sim.tile_state(tile) else nil
        if tile and state and (state.walkable or state.occupied or blocks(tile)) then
            return tile
        end
    end
    return nil
end

local function open_space(at: TileAddress, x: number, y: number): boolean
    local tile = sim.map_tile(at, x, y, at.z)
    local state = if tile then sim.tile_state(tile) else nil
    return tile ~= nil
        and state ~= nil
        and not state.walkable
        and not state.occupied
        and state.gravity <= 0
        and not blocks(tile)
end

-- The way off an outside edge into open space: `away` if it can be.
function spots.way_off(at: TileAddress, away: string): Way?
    local found: Way? = nil
    for _, way in WAYS do
        if (not found or way.word == away) and open_space(at, at.x + way.x, at.y + way.y) then
            found = way
        end
    end
    return found
end

-- The nearest free tile round a column, among the rings `from` to `to`. Every
-- column has its own height, so beside a wall's top this is the roof next to
-- it. With `away` it is a weightless edge with a way off. Keep it to some 100
-- columns: four rings without room took 50 ms in a test build, a whole tick.
function spots.nearest(map: TileAddress, column: Column, from: number, to: number, away: string?): TileAddress?
    local extent = sim.map_extent(map)
    if not extent then
        return nil
    end
    local lowest = column.bottom or extent.lowest
    local top = math.clamp(column.top // 1, extent.lowest, extent.lowest + extent.depth - 1)
    for ring = from, to do
        for dy = -ring, ring do
            -- Only the rim of the square: the inside is already looked at.
            local step = if math.abs(dy) == ring then 1 else 2 * ring
            for dx = -ring, ring, math.max(step, 1) do
                local tile = ground(map, column.x + dx, column.y + dy, top, lowest)
                local state = if tile then sim.tile_state(tile) else nil
                if
                    tile
                    and state
                    and state.walkable
                    and not state.occupied
                    and (not away or (state.gravity <= 0 and spots.way_off(tile, away)))
                then
                    return tile
                end
            end
        end
    end
    return nil
end

return table.freeze(spots)
