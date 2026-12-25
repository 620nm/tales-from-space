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

-- The tile a hovering ship's gate is over, and how it lies there.
local function under_gate(deck: berths.Frame): (number?, number?, number?, MapInstance?)
    local pose = sim.chart.pose({ guest = deck.gate.instance })
    if not pose then
        return nil, nil, nil, nil
    end
    local x, y, turns = berths.over(deck, pose)
    return x, y, turns, pose.base
end

-- Solid by itself: a wall or a rock. A locker or a machine may be cleared away.
local function solid(at: TileAddress): boolean
    local solidity = sim.solid_at(at, "walk")
    return solidity ~= nil and solidity.blocking and #solidity.dense == 0
end

-- The level a column's highest thing stands on or is, seen from above.
local function surface(map: TileAddress, x: number, y: number, extent: MapExtent): (TileAddress?, boolean)
    for z = extent.lowest + extent.depth - 1, extent.lowest, -1 do
        local at = sim.map_tile(map, x, y, z)
        local state = if at then sim.tile_state(at) else nil
        if at and state then
            if solid(at) then
                return at, true
            elseif state.walkable or state.occupied then
                return at, false
            end
        end
    end
    return nil, false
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

-- Where the ship would stand, or the first thing against it and where all that is
-- against it lies. A roof is told
-- from the ground by what carries it: only ground has a natural block below.
function landing_site.look(route: berths.Route, flight: berths.Flight): (berths.Pad?, Fault?, Side?)
    local deck = berths.deck(route, flight)
    if not deck then
        return nil, "edge", nil
    end
    local gate_x, gate_y, turns, base = under_gate(deck)
    local corner = if base then base:tile(0, 0) else nil
    local extent = if corner then sim.map_extent(corner) else nil
    if not gate_x or not gate_y or not turns or not corner or not extent then
        return nil, "edge", nil
    end
    local gate = sim.map_tile(corner, gate_x, gate_y, corner.z)
    if not gate then
        return nil, "edge", nil
    end
    berths.measure(route, flight)
    local hull = berths.hull(flight)
    local aft_x, aft_y = 0, 1
    for _ = 1, turns do
        aft_x, aft_y = -aft_y, aft_x
    end
    -- A berth is kept for its own service, even while it is empty.
    local mine = berths.ground_of(hull, { gate = gate, aft_x = aft_x, aft_y = aft_y })
    local ship = false
    for _, other in berths.taken(corner.instance) do
        if berths.meet(mine, other.ground) then
            if not other.ship then
                return nil, "pad", nil
            end
            ship = true
        end
    end
    if ship then
        return nil, "ship", nil
    end
    local level: number? = nil
    -- What is wrong with one tile of the ground, if anything.
    local function fault_at(across: number, along: number): Fault?
        local x = gate_x + across * aft_y + along * aft_x
        local y = gate_y - across * aft_x + along * aft_y
        -- The outermost tiles have no ground beyond them to land beside.
        if x < 1 or y < 1 or x >= extent.width - 1 or y >= extent.height - 1 then
            return "edge"
        end
        local top, blocked = surface(corner, x, y, extent)
        if not top then
            return "void"
        end
        local below = sim.map_tile(top, top.x, top.y, top.z - 1)
        if not below or not sim.ground.block(below) then
            return if blocked and sim.ground.block(top) then "rough" else "roof"
        elseif (blocked and sim.ground.block(top)) or (level and level ~= top.z) then
            return "rough"
        end
        level = top.z
        return nil
    end
    local fault: Fault? = nil
    local bad, sum_across, sum_along = 0, 0, 0
    for along = 0, hull.length - 1 do
        for across = -hull.half_width, hull.half_width do
            local found = fault_at(across, along)
            if found then
                if not fault then
                    fault = found
                end
                bad += 1
                sum_across += across
                sum_along += along
            end
        end
    end
    if fault then
        return nil, fault, side_of(hull, sum_across / bad, sum_along / bad)
    end
    local at = if level then sim.map_tile(corner, gate_x, gate_y, level) else nil
    if not at or not level then
        return nil, "void", nil
    end
    -- The rest the engine knows better: it is asked for the very landing.
    local answer = landing_move.try_spot(deck.gate.instance, route.placement, at, turns)
    if answer.reason and not berths.PASSING[answer.reason] then
        for _, blocker in answer.blockers do
            local dx, dy = blocker.at.x - gate_x, blocker.at.y - gate_y
            bad += 1
            sum_across += dx * aft_y - dy * aft_x
            sum_along += dx * aft_x + dy * aft_y
        end
        local why = landing_move.in_the_way(answer.blockers)
        local found: Fault = if why == "ground" then "rough" else why
        return nil, found, if bad > 0 then side_of(hull, sum_across / bad, sum_along / bad) else nil
    end
    return { x = gate_x, y = gate_y, z = level, turns = turns }, nil, nil
end

return table.freeze(landing_site)
