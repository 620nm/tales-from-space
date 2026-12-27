-- One terrain echo per cell of the intake display, centered on the head.
local sonar = {}

type Edge = { from: number, to: number }
type Sample = { at: TileAddress?, dense: boolean, wall: boolean, floor: boolean }
type Scan = { head: TileAddress, left: number, top: number, z: number, samples: { Sample } }

-- The square raster in ui/documents/intake-sonar.ts.
local RADIUS = 5
local WIDTH = 2 * RADIUS + 1
local CENTER = RADIUS * WIDTH + RADIUS + 1

-- Trace center to center. Compare distances to the next grid lines as
-- integer cross products. At a corner the ray must clear both side cells
-- and all four edges, including doors mounted on a single face.
local function ray(dx: number, dy: number): { Edge }
    local edges: { Edge } = {}
    local sx = if dx < 0 then -1 else 1
    local sy = if dy < 0 then -WIDTH else WIDTH
    local nx, ny = math.abs(dx), math.abs(dy)
    local x, y, cell = 0, 0, CENTER
    while x < nx or y < ny do
        local tx, ty = (2 * x + 1) * ny, (2 * y + 1) * nx
        if tx <= ty then
            edges[#edges + 1] = { from = cell, to = cell + sx }
            x += 1
        end
        if ty <= tx then
            edges[#edges + 1] = { from = cell, to = cell + sy }
            y += 1
        end
        if tx == ty then
            local diagonal = cell + sx + sy
            edges[#edges + 1] = { from = cell + sx, to = diagonal }
            edges[#edges + 1] = { from = cell + sy, to = diagonal }
            cell = diagonal
        else
            cell += if tx < ty then sx else sy
        end
    end
    return edges
end

local RAYS: { { Edge } } = {}
for dy = -RADIUS, RADIUS do
    for dx = -RADIUS, RADIUS do
        RAYS[#RAYS + 1] = ray(dx, dy)
    end
end
table.freeze(RAYS)

local function sample(at: TileAddress?): Sample
    local solid = if at then sim.solid_at(at, "walk") else nil
    local dense = solid ~= nil and #solid.dense > 0
    local door = if dense and at then sim.door.at(at) else nil
    return {
        at = at,
        dense = dense,
        floor = solid ~= nil and solid.floor_blocking,
        wall = solid == nil or solid.blocking or (door ~= nil and not door.open),
    }
end

local function trace(scan: Scan, target: number, edges: { Edge }): string
    local samples = scan.samples
    for _, edge in edges do
        local dest = edge.to
        local next_cell = samples[dest]
        if not next_cell then
            local x = scan.left + (dest - 1) % WIDTH
            local y = scan.top + (dest - 1) // WIDTH
            next_cell = sample(sim.map_tile(scan.head, x, y, scan.z))
            samples[dest] = next_cell
        end
        local previous = samples[edge.from]
        local from, to = previous.at, next_cell.at
        if not from or not to then
            return "?"
        end
        -- A one-step crossing checks the edge only. Whole-tile occupants
        -- at either end never become echoes or cast shadows.
        if
            next_cell.wall
            or ((previous.dense or next_cell.dense) and not sim.query.crossing(from, to, "walk"))
        then
            return if dest == target then "#" else "?"
        end
    end
    return if samples[target].floor then "." else "~"
end

function sonar.scan(head: TileAddress): string
    local scan: Scan = {
        head = head,
        left = head.x - RADIUS,
        top = head.y - RADIUS,
        z = head.z,
        samples = { [CENTER] = sample(head) },
    }
    local echo: { string } = {}
    for target, edges in RAYS do
        echo[target] = trace(scan, target, edges)
    end
    return table.concat(echo)
end

return sonar
