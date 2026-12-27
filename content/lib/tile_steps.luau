-- One tile's step each compass way, on a map whose rows count south, and the
-- tile that lies beside another.
local tile_steps = {}

export type TileStep = { read x: number, read y: number }

local STEPS: { [string]: TileStep } = {
    north = table.freeze({ x = 0, y = -1 }),
    south = table.freeze({ x = 0, y = 1 }),
    east = table.freeze({ x = 1, y = 0 }),
    west = table.freeze({ x = -1, y = 0 }),
    northeast = table.freeze({ x = 1, y = -1 }),
    northwest = table.freeze({ x = -1, y = -1 }),
    southeast = table.freeze({ x = 1, y = 1 }),
    southwest = table.freeze({ x = -1, y = 1 }),
}
table.freeze(STEPS)
tile_steps.STEPS = STEPS

-- Nil past the map's edge, which a thing drifting in open space can reach.
function tile_steps.beside(at: TileAddress, dx: number, dy: number): TileAddress?
    return sim.map_tile(at, at.x + dx, at.y + dy, at.z)
end

-- The next tile from `at` toward a compass word; nil also for no such word.
function tile_steps.toward(at: TileAddress, facing: string): TileAddress?
    local step = STEPS[facing]
    return if step ~= nil then tile_steps.beside(at, step.x, step.y) else nil
end

return tile_steps
