-- Where something put out of a vehicle comes down. `sim.entity.transfer` asks
-- nothing about the way there, so the way is judged here, step by step.
local landing = {}

export type Offset = { read x: number, read y: number }

-- What stands on one side of its tile. `sim.solid_at` lists these with the
-- things that fill a tile; `edge_open` judges the side they are on.
local ON_EDGE: { [string]: boolean } = table.freeze({
    window = true,
    window_lead = true,
    window_reinforced = true,
    window_reinforced_lead = true,
    windoor = true,
    windoor_secure = true,
}) :: { [string]: boolean }

-- Whether the way can lead over this tile. Loose things and bodies let it by;
-- walls and fittings do not.
local function lets_past(origin: TileAddress, dx: number, dy: number): boolean
    local tile = sim.map_tile(origin, origin.x + dx, origin.y + dy, origin.z)
    if tile == nil then
        return false
    end
    local solid = sim.solid_at(tile, "walk")
    if solid == nil then
        return true
    elseif solid.blocking then
        return false
    end
    for _, thing in solid.dense do
        if thing.anchored and not ON_EDGE[thing.base or thing.prototype or ""] then
            return false
        end
    end
    return true
end

-- One step between touching tiles, past the panes and windoors on the sides it
-- crosses. A barrier that faces another way does not count.
local function edge_open(from: TileAddress, to: TileAddress?): boolean
    return to ~= nil and sim.query.crossing(from, to, "walk")
end

-- The tile `dx`, `dy` (at most two away) from a vehicle, or nil when only a way
-- through a wall, pane or shut door leads there.
function landing.tile(origin: TileAddress, dx: number, dy: number): TileAddress?
    local near_x, near_y = math.clamp(dx, -1, 1), math.clamp(dy, -1, 1)
    local near = sim.map_tile(origin, origin.x + near_x, origin.y + near_y, origin.z)
    if near == nil or not edge_open(origin, near) then
        return nil
    elseif near_x == dx and near_y == dy then
        return near -- a body walks past a closed corner, so it leaves by one too
    elseif not lets_past(origin, near_x, near_y) then
        return nil
    elseif near_x ~= 0 and near_y ~= 0 and not (lets_past(origin, near_x, 0) or lets_past(origin, 0, near_y)) then
        return nil
    end
    local corner = near_x ~= dx and near_y ~= dy
    if corner and not (lets_past(origin, dx, near_y) or lets_past(origin, near_x, dy)) then
        return nil
    end
    local far = sim.map_tile(origin, origin.x + dx, origin.y + dy, origin.z)
    return if edge_open(near, far) then far else nil
end

local function is_clear(at: TileAddress): boolean
    local solid = sim.solid_at(at, "walk")
    if solid ~= nil and solid.blocking then
        return false
    end
    return #sim.query.range(at, 0, { kind = "body" }) == 0 and #sim.query.range(at, 0, { kind = "structure" }) == 0
end

-- The first clear tile among `offsets` from `first` on, else the first one a way
-- leads to at all. The transfer may still refuse that one.
function landing.pick(
    origin: TileAddress,
    offsets: { Offset },
    first: number,
    reserved: { [number]: boolean }?
): (number?, TileAddress?)
    local fallback_index: number? = nil
    local fallback: TileAddress? = nil
    for index = first, #offsets do
        if reserved ~= nil and reserved[index] then
            continue
        end
        local at = landing.tile(origin, offsets[index].x, offsets[index].y)
        if at == nil then
            continue
        elseif is_clear(at) then
            return index, at
        elseif fallback == nil then
            fallback_index, fallback = index, at
        end
    end
    return fallback_index, fallback
end

return table.freeze(landing)
