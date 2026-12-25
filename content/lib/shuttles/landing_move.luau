-- The order that moves a ship to a berth, to its own map or to a spot in the open,
-- and what an answer says is in the way.
local crush = require("@lib/shuttles/crush")

local landing_move = {}
-- How many things in the way the engine names (docs/luau-api/maps-move-region.md).
local BLOCKERS_TOLD = 16

-- A launch pushes aside what is in its way too, but kills nobody (crush.luau): it
-- is not announced to whoever is up there. Nothing plugged in or linked across the
-- hull holds the ship at either end, and it is over the place it leaves, or no
-- longer over the one it comes to, in the tick it moves. `fits` are the sites it
-- must still fit when people have built onto it there.
function landing_move.to_site(instance: MapInstance, placement: string, map: MapInstance, site: string, fits: { RegionSite }?): RequestId
    return sim.maps.move_region({
        instance = instance,
        placement = placement,
        target = { map = map, site = site },
        fits = fits,
        occupants = crush.OCCUPANTS,
        built = crush.BUILT,
        connections = "cut",
        chart = "follow",
    })
end

-- At a spot only what may be cleared goes. The first order clears nothing that is
-- built, and its answer says what is there; the second one is `clearing`.
function landing_move.to_spot(instance: MapInstance, placement: string, at: TileAddress, turns: number, clearing: boolean): RequestId
    return sim.maps.move_region({
        instance = instance,
        placement = placement,
        target = { at = at, turns = turns },
        occupants = crush.OCCUPANTS,
        built = if clearing then crush.BUILT else "refuse",
        connections = "cut",
        chart = "follow",
    })
end

-- What keeps a ship from a spot. The station's walls and floors stay, and so do the
-- map's own ground and other ships. A full list may hide one of them. Nil when all
-- of it may be cleared.
function landing_move.in_the_way(blockers: { RegionMoveBlocker }): string?
    local kinds: { [string]: boolean } = {}
    for _, blocker in blockers do
        kinds[blocker.class] = true
    end
    if kinds.region then
        return "ship"
    elseif kinds.ground then
        return "ground"
    elseif kinds.turf or #blockers >= BLOCKERS_TOLD then
        return "built"
    end
    return if #blockers == 0 then "other" else nil
end

return table.freeze(landing_move)
