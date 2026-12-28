-- The order that moves a ship to a berth, to its own map or to a spot in the open,
-- and what an answer says is in the way.
local crush = require("@lib/shuttles/crush")

local landing_move = {}

-- Before boarding, put an empty ship at its other berth on this same map.
-- Nothing has been warned away, so do not displace people or clear the pad.
function landing_move.reposition(instance: MapInstance, placement: string, site: string): RequestId
    return sim.maps.move_region({
        instance = instance,
        placement = placement,
        target = { site = site },
        connections = "cut",
    })
end

-- A launch pushes aside what is in its way too, but kills nobody (crush.luau): it
-- is not announced to whoever is up there. Nothing plugged in or linked across the
-- hull holds the ship at either end, and it is over the place it leaves, or no
-- longer over the one it comes to, in the tick it moves. `fits` are the sites it
-- must still fit when people have built onto it there.
function landing_move.to_site(
    instance: MapInstance,
    placement: string,
    map: MapInstance,
    site: string,
    fits: { RegionSite }?,
    chart: RegionChart?
): RequestId
    return sim.maps.move_region({
        instance = instance,
        placement = placement,
        target = { map = map, site = site },
        fits = fits,
        occupants = crush.OCCUPANTS,
        push_limit = crush.PUSH_LIMIT,
        built = crush.BUILT,
        connections = "cut",
        chart = chart or "follow",
    })
end

-- At a spot people, loose things and furniture go. Floors, walls, cables and pipes
-- that people have laid stay, and so do the map's own ground and other ships.
local function spot_request(instance: MapInstance, placement: string, at: TileAddress, turns: number): MapsMoveRegionRequest
    return {
        instance = instance,
        placement = placement,
        target = { at = at, turns = turns },
        occupants = crush.OCCUPANTS,
        push_limit = crush.PUSH_LIMIT,
        built = "structures",
        connections = "cut",
        chart = "follow",
    }
end

function landing_move.to_spot(instance: MapInstance, placement: string, at: TileAddress, turns: number): RequestId
    return sim.maps.move_region(spot_request(instance, placement, at, turns))
end

-- What the same order would be answered now.
function landing_move.try_spot(instance: MapInstance, placement: string, at: TileAddress, turns: number): MapsRegionCheck
    return sim.maps.check_region(spot_request(instance, placement, at, turns))
end

-- What keeps a ship from a spot. The engine names ground and other ships alone when
-- there are any.
function landing_move.in_the_way(blockers: { RegionMoveBlocker }): "ship" | "ground" | "built" | "cables" | "other"
    local kinds: { [string]: boolean } = {}
    for _, blocker in blockers do
        kinds[blocker.class] = true
    end
    if kinds.region then
        return "ship"
    elseif kinds.ground then
        return "ground"
    elseif kinds.turf then
        return "built"
    end
    return if kinds.conduit or kinds.connection then "cables" else "other"
end

return table.freeze(landing_move)
