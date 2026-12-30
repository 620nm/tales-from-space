-- Whether a ship in the air could set down under itself, before anybody is warned
-- of it. The landing itself is judged again when it comes (dispatch.luau).
local berths = require("@lib/shuttles/berths")
local landing_move = require("@lib/shuttles/landing_move")

local landing_site = {}

-- Why not, in the words of the panel: outside the charted ground, a roof or a
-- deck below, no level ground, no ground at all, another ship, a berth, or a floor
-- or a wall, cables or pipes that people have laid in the open.
export type Fault = "edge" | "roof" | "rough" | "void" | "ship" | "pad" | "built" | "cables" | "other"
-- Where along the hull that is, as the pilot faces.
export type Side = "bow" | "stern" | "port" | "starboard" | "middle"
-- A tile of the deck: to starboard of the gate, and aft of it.
export type Cell = { read across: number, read along: number }
-- Tiles of the ship's own map.
export type Area = { x: number, y: number, width: number, height: number }
-- `pad` when there is room, else what is wrong and where. `deck` is the ship's own
-- shape, where it was asked for.
export type Look = { pad: berths.Pad?, fault: Fault?, side: Side?, deck: { Cell }, bad: { Cell } }

-- The tile a hovering ship's gate is over, and how it lies there.
local function under_gate(deck: berths.Frame): (number?, number?, number?, MapInstance?)
    local pose = sim.chart.pose({ guest = deck.gate.instance })
    if not pose then
        return nil, nil, nil, nil
    end
    local x, y, turns = berths.over(deck, pose)
    return x, y, turns, pose.base
end

-- The level a ship would stand on: that over the highest ground of one column,
-- whatever people have built on it.
local function ground_level(map: TileAddress, x: number, y: number, extent: MapExtent): number?
    for z = extent.lowest + extent.depth - 1, extent.lowest, -1 do
        local at = sim.map_tile(map, x, y, z)
        if at and sim.ground.block(at) then
            return z + 1
        end
    end
    return nil
end

local function side_of(hull: berths.Hull, across: number, along: number): Side
    local out, back = across / hull.half_width, 2 * along / (hull.length - 1) - 1
    if math.abs(out) < 0.5 and math.abs(back) < 0.5 then
        return "middle"
    elseif math.abs(out) >= math.abs(back) then
        return if out < 0 then "port" else "starboard"
    end
    return if back < 0 then "bow" else "stern"
end

-- The tiles of the ship's deck, as it is now with all that people have built onto
-- it. The engine is asked how it would lie at the berth it is bound for: the shape
-- is the same anywhere.
function landing_site.deck(route: berths.Route, flight: berths.Flight): { Cell }
    local home: berths.Stop = if flight.target == "spot" then flight.home or "apron" else flight.target
    local lies, pad = berths.deck(route, flight), berths.pad(route, flight, home)
    local tiles = if lies and pad
        then sim.maps.region_outline({
            instance = lies.gate.instance,
            placement = route.placement,
            target = { at = pad.gate, turns = berths.turns(pad) },
        })
        else nil
    local cells: { Cell } = {}
    if tiles and pad then
        for _, tile in tiles do
            if tile.z == pad.gate.z then
                local dx, dy = tile.x - pad.gate.x, tile.y - pad.gate.y
                cells[#cells + 1] = { across = dx * pad.aft_y - dy * pad.aft_x, along = dx * pad.aft_x + dy * pad.aft_y }
            end
        end
    end
    return cells
end

-- The same tiles as few rectangles on the ship's own map, where every ship points
-- north: runs along a row, joined with equal ones in the rows below.
function landing_site.areas(cells: { Cell }, gate: TileAddress): { Area }
    local rows: { [number]: { number } } = {}
    local first, last = math.huge, -math.huge
    for _, cell in cells do
        local row = rows[cell.along] or {}
        if not table.find(row, cell.across) then
            row[#row + 1] = cell.across
        end
        rows[cell.along] = row
        first, last = math.min(first, cell.along), math.max(last, cell.along)
    end
    local areas: { Area } = {}
    for along = first, last do
        local row = rows[along] or {}
        table.sort(row)
        local index = 1
        while index <= #row do
            local from = row[index]
            while row[index + 1] == row[index] + 1 do
                index += 1
            end
            local x, y, width = gate.x + from, gate.y + along, row[index] - from + 1
            local joined = false
            for _, area in areas do
                if area.x == x and area.width == width and area.y + area.height == y then
                    area.height += 1
                    joined = true
                    break
                end
            end
            if not joined then
                areas[#areas + 1] = { x = x, y = y, width = width, height = 1 }
            end
            index += 1
        end
    end
    return areas
end

local function no(fault: Fault, hull: berths.Hull?, deck: { Cell }, bad: { Cell }): Look
    local across, along = 0, 0
    for _, cell in bad do
        across += cell.across
        along += cell.along
    end
    local side = if hull and #bad > 0 then side_of(hull, across / #bad, along / #bad) else nil
    return { fault = fault, side = side, deck = deck, bad = bad }
end

-- The first half of a look at the ground: where the ship would stand, or the first
-- thing against it and all the tiles where something is. The engine has not been
-- asked yet (`ask`). Each half takes a handler of its own: together they take longer
-- than one is given on a large map.
function landing_site.walk(route: berths.Route, flight: berths.Flight): Look
    local deck = berths.deck(route, flight)
    if not deck then
        return no("edge", nil, {}, {})
    end
    berths.measure(route, flight)
    local hull, cells = berths.hull(flight), landing_site.deck(route, flight)
    local gate_x, gate_y, turns, base = under_gate(deck)
    local corner = if base then base:tile(0, 0) else nil
    local extent = if corner then sim.map_extent(corner) else nil
    local gate = if corner and gate_x and gate_y then sim.map_tile(corner, gate_x, gate_y, corner.z) else nil
    if not gate_x or not gate_y or not turns or not corner or not extent or not gate then
        return no("edge", nil, cells, {})
    end
    local aft_x, aft_y = 0, 1
    for _ = 1, turns do
        aft_x, aft_y = -aft_y, aft_x
    end
    -- A berth is kept for its own service, even while it is empty.
    local mine = berths.ground_of(hull, { gate = gate, aft_x = aft_x, aft_y = aft_y })
    local ship = false
    local taken = berths.taken(corner.instance)
    if not taken then
        return no("other", hull, cells, {})
    end
    for _, other in taken do
        if berths.meet(mine, other.ground) then
            if not other.ship then
                return no("pad", hull, cells, {})
            end
            ship = true
        end
    end
    if ship then
        return no("ship", hull, cells, {})
    end
    local level = ground_level(corner, gate_x, gate_y, extent)
    if not level then
        return no("void", hull, cells, {})
    end
    -- What is wrong with one tile of the ground, if anything.
    local function fault_at(cell: Cell): Fault?
        local x = gate_x + cell.across * aft_y + cell.along * aft_x
        local y = gate_y - cell.across * aft_x + cell.along * aft_y
        -- The outermost tiles have no ground beyond them to land beside.
        if x < 1 or y < 1 or x >= extent.width - 1 or y >= extent.height - 1 then
            return "edge"
        end
        local at, below = sim.map_tile(corner, x, y, level), sim.map_tile(corner, x, y, level - 1)
        local state = if at then sim.tile_state(at) else nil
        if not at or not state then
            return "void"
        elseif not state.exposed then
            if sim.ground.block(at) then
                return "rough"
            elseif state.walkable or state.occupied then
                return "roof"
            end
            -- A wall, which the engine tells from a building's roof.
        end
        return if below and sim.ground.block(below) then nil else "rough"
    end
    local fault: Fault? = nil
    local bad: { Cell } = {}
    for _, cell in cells do
        local found = fault_at(cell)
        if found then
            if not fault then
                fault = found
            end
            bad[#bad + 1] = cell
        end
    end
    if fault then
        return no(fault, hull, cells, bad)
    end
    return { pad = { x = gate_x, y = gate_y, z = level, turns = turns }, deck = cells, bad = bad }
end

-- The second half, for a ship that still hangs where the first one found room. The
-- engine knows the rest better: it is asked for the very landing.
function landing_site.ask(route: berths.Route, flight: berths.Flight, pad: berths.Pad): Look
    local deck = berths.deck(route, flight)
    local pose = if deck then sim.chart.pose({ guest = deck.gate.instance }) else nil
    local corner = if pose then pose.base:tile(0, 0) else nil
    local at = if corner then sim.map_tile(corner, pad.x, pad.y, pad.z) else nil
    if not deck or not at then
        return no("edge", nil, {}, {})
    end
    local answer = landing_move.try_spot(deck.gate.instance, route.placement, at, pad.turns)
    if not answer.reason or berths.PASSING[answer.reason] then
        return { pad = pad, deck = {}, bad = {} }
    end
    local frame = berths.frame(at, pad.turns)
    local bad: { Cell } = {}
    for _, blocker in answer.blockers do
        local dx, dy = blocker.at.x - at.x, blocker.at.y - at.y
        bad[#bad + 1] = { across = dx * frame.aft_y - dy * frame.aft_x, along = dx * frame.aft_x + dy * frame.aft_y }
    end
    local why = landing_move.in_the_way(answer.blockers)
    return no(if why == "ground" then "rough" else why, berths.hull(flight), {}, bad)
end

return table.freeze(landing_site)
