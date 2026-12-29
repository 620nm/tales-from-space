-- Last resort for the configured fallback job. Marker permissions are
-- never broadened: only unmarked, empty ground counts.
local breathing = require("@lib/breathing")
local limits = require("@lib/atmos/air_alarm_limits")
local readings = require("@lib/atmos/air_alarm_readings")
local tile_key = require("@lib/tile_key")
local tile_steps = require("@lib/tile_steps")

local fallback_spawn = {}

local STANDARD = limits.set_of({}, "standard")
local NEIGHBORS = { "north", "east", "south", "west" }
local SPARE_FUEL = 0.35
local PAGE = 8
local searches: { [string]: { start: string, after: number } } = {}

function fallback_spawn.reset(): ()
    table.clear(searches)
end

-- A refused post releases its private map. Carry only a scan offset
-- across reposts by that player, and only for the same local bounds.
local function search_key(start: TileAddress, poster: string?): string
    if poster then
        local size = sim.map_extent(start)
        if size then
            return `{start.x}:{start.y}:{start.z}/{size.width}:{size.height}:{size.lowest}:{size.depth}`
        end
    end
    return tile_key.of(start)
end

local function safe(at: TileAddress, used: { [string]: number }, tick: number): boolean
    if used[tile_key.of(at)] == tick then
        return false
    end
    local air = sim.matter_read(at.matter)
    if not air or not breathing.is_fit(air) or readings.danger(readings.judge(STANDARD, air).causes) == "hazard" then
        return false
    end
    return #sim.query.range(at, 0, { prototype = "player_spawn" }) == 0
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

-- The native cursor skips walls, void and occupants across the instance.
-- Resume a long search on retry. Leave fuel for allocation and replies.
function fallback_spawn.find(
    start: TileAddress,
    count: number,
    used: { [string]: number },
    poster: string?
): { TileAddress }
    local tick = sim.tick()
    local owner = if poster then "post:" .. poster else "round"
    local key = search_key(start, poster)
    local prior = searches[owner]
    local cursor = if prior and prior.start == key then prior.after else nil
    local resumed = cursor ~= nil
    local open: { TileAddress } = {}
    local isolated: { TileAddress } = {}
    while sim.headroom() >= SPARE_FUEL do
        local page = sim.query.vacant_tiles({ start = start, after = cursor, limit = PAGE })
        for _, at in page.tiles do
            if safe(at, used, tick) then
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
        cursor = page.next_cursor
        if not cursor then
            -- A repaired map can have new ground before the old cursor.
            if not resumed or #open + #isolated > 0 then
                break
            end
            resumed = false
        end
    end
    searches[owner] = if cursor then { start = key, after = cursor } else nil
    for index = 1, math.min(count - #open, #isolated) do
        open[#open + 1] = isolated[index]
    end
    return open
end

return table.freeze(fallback_spawn)
