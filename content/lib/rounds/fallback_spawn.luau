-- Last resort for the configured fallback job. Marker permissions are
-- never broadened: only unmarked, empty ground counts.
local breathing = require("@lib/breathing")
local limits = require("@lib/atmos/air_alarm_limits")
local readings = require("@lib/atmos/air_alarm_readings")
local tile_key = require("@lib/tile_key")
local tile_steps = require("@lib/tile_steps")

local fallback_spawn = {}

type SpawnSearch = { start: string, next_tile: number }

local STANDARD = limits.set_of({}, "standard")
local NEIGHBORS = { "north", "east", "south", "west" }
local SPARE_FUEL = 0.35
local PAGE = 8
-- A row limit bounds accepted tiles only. Bound rejected probes too, so a
-- long stretch of void leaves fuel for the join handler to reply.
local WINDOW_TILES = 4096
local searches: { [string]: SpawnSearch } = {}

function fallback_spawn.reset(): ()
    table.clear(searches)
end

-- A refused post releases its private map. Carry only a scan offset
-- across reposts by that player, and only for the same local bounds.
local function search_key(start: TileAddress, size: MapExtent, poster: string?): string
    if poster then
        return `{start.x}:{start.y}:{start.z}/{size.width}:{size.height}:{size.lowest}:{size.depth}`
    end
    return tile_key.of(start)
end

local function tile_index(at: TileAddress, size: MapExtent): number
    return ((at.z - size.lowest) * size.height + at.y) * size.width + at.x
end

-- Each box is a contiguous run in tile order, either part of one row or
-- complete rows on one level. Page ground first. Testing occupancy here
-- could exhaust the scan on the standers of a single crowded tile.
local function ground_window(
    start: TileAddress,
    size: MapExtent,
    index: number,
    remaining: number
): (TilePage?, number)
    local width, height = size.width, size.height
    local row = index // width
    local x, y, z = index % width, row % height, size.lowest + row // height
    local first = sim.map_tile(start, x, y, z)
    if not first then
        return nil, 1
    end
    local room = math.min(remaining, WINDOW_TILES)
    local span = if x == 0 and room >= width
        then math.min(room // width, height - y) * width
        else math.min(room, width - x)
    local last = if span == 1
        then first
        else sim.map_tile(start, (x + span - 1) % width, y + (x + span - 1) // width, z)
    return sim.query.tiles({
        shape = { box = { min = first, max = last or first } },
        filter = { walkable = true },
        limit = PAGE,
    }), if last then span else 1
end

local function safe(at: TileAddress, used: { [string]: number }, tick: number): boolean?
    local state = sim.tile_state(at)
    if not state or not state.walkable or state.occupied or used[tile_key.of(at)] == tick then
        return false
    end
    local air = sim.matter_read(at.matter)
    if not air or not breathing.is_fit(air) or readings.danger(readings.judge(STANDARD, air).causes) == "hazard" then
        return false
    end
    local marked = sim.query.things({
        center = at,
        shape = { circle = { radius = 0 } },
        filter = { prototype = "player_spawn", placement = "placed" },
        mode = "any",
    }).any
    return if marked == nil then nil else not marked
end

local function has_exit(at: TileAddress): boolean
    for _, direction in NEIGHBORS do
        local beside = tile_steps.toward(at, direction)
        local state = if beside then sim.tile_state(beside) else nil
        if beside and state and state.walkable and sim.query.crossing(at, beside, "walk") then
            return true
        end
    end
    return false
end

-- A page cursor belongs to one snapshot. Resume a retry at the saved
-- local tile with fresh vacancy checks, wrapping once around the map.
-- Nil leaves the caller only enough fuel to defer the whole assignment.
function fallback_spawn.find(
    start: TileAddress,
    count: number,
    used: { [string]: number },
    poster: string?
): { TileAddress }?
    local size = sim.map_extent(start)
    if not size then
        return {}
    end
    local tick = sim.tick()
    local owner = if poster then "post:" .. poster else "round"
    local key = search_key(start, size, poster)
    local prior = searches[owner]
    local retry = if prior and prior.start == key then prior.next_tile else nil
    local index = retry or tile_index(start, size)
    local total = size.width * size.height * size.depth
    local remaining, span = total, 0
    local cursor: QueryCursor? = nil
    local open: { TileAddress } = {}
    local isolated: { TileAddress } = {}
    while remaining > 0 and sim.headroom() >= SPARE_FUEL do
        local window: TilePage?
        if cursor then
            window = sim.query.tiles({ after = cursor, limit = PAGE })
        else
            -- Check a deferred candidate on its own before scanning ahead.
            window, span = ground_window(start, size, index, if retry then 1 else remaining)
            retry = nil
        end
        if not window then
            index = (index + span) % total
            remaining -= span
            continue
        end
        local page: TilePage = window
        if page.cut_short then
            -- Check the first match on its own next time. An interrupted
            -- empty run skips one cell so a single probe cannot strand us.
            local first = page.rows[1]
            searches[owner] = {
                start = key,
                next_tile = if first then tile_index(first, size) else (index + 1) % total,
            }
            return nil
        end
        local deferred: TileAddress? = nil
        for _, at in page.rows do
            if sim.headroom() < SPARE_FUEL then
                deferred = at
                break
            end
            local vacant = safe(at, used, tick)
            if vacant == nil then
                searches[owner] = { start = key, next_tile = (tile_index(at, size) + 1) % total }
                return nil
            end
            if vacant then
                if has_exit(at) then
                    open[#open + 1] = at
                    if #open == count then
                        searches[owner] = nil
                        return open
                    end
                elseif #isolated < count then
                    isolated[#isolated + 1] = at
                end
            end
        end
        if deferred then
            index = tile_index(deferred, size)
            break
        end
        cursor = page.next_cursor
        local visited = span
        if cursor then
            local last = page.rows[#page.rows]
            visited = if last then tile_index(last, size) - index + 1 else 0
        end
        span -= visited
        index = (index + visited) % total
        remaining -= visited
    end
    searches[owner] = if remaining > 0 then { start = key, next_tile = index } else nil
    for i = 1, math.min(count - #open, #isolated) do
        open[#open + 1] = isolated[i]
    end
    return open
end

return table.freeze(fallback_spawn)
