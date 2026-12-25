-- Whether the air aboard a ship can get out past its hull. Looked at when somebody
-- asks the controls, never on a clock.
local berths = require("@lib/shuttles/berths")

local holes = {}

-- A tile still to look at, and the one it was reached from.
type Step = { across: number, along: number, from: TileAddress? }

local STEPS: { { read across: number, read along: number } } = {
    { across = 0, along = 1 }, { across = 0, along = -1 }, { across = 1, along = 0 }, { across = -1, along = 0 },
}
table.freeze(STEPS)

-- A wall, a pane or a shut door. A girder or an open door lets the air through.
local function sealed(at: TileAddress): boolean
    local solidity = sim.solid_at(at, "walk")
    if solidity and solidity.blocking then
        return true
    end
    local door = sim.door.at(at)
    return door ~= nil and not door.open
end

local function covered(at: TileAddress): boolean
    local state = sim.tile_state(at)
    return state ~= nil and (state.walkable or state.occupied)
end

-- The last tile aboard before the air gets out, or nil while the hull holds. It
-- follows the cabin from its panel on, but not into the sleeve of the hatch, which
-- is a door to every side. The way out is past the ship's own tiles, or up where
-- the roof is gone. At rest a hole in the deck is not seen: the ground is its floor.
function holes.find(route: berths.Route, flight: berths.Flight): TileAddress?
    local instance = berths.aboard(route, flight)
    if not instance then
        return nil
    end
    local hull = berths.hull(flight)
    local first: Step = { across = berths.PANEL.across, along = berths.PANEL.along }
    local seen: { [string]: boolean } = { ["0,0"] = true, ["0,1"] = true, [`{first.across},{first.along}`] = true }
    local queue: { Step } = { first }
    local next_index = 1
    while queue[next_index] do
        local here = queue[next_index]
        next_index += 1
        local at = berths.cell(instance, route.placement, hull, here.across, here.along, 0)
        if not at then
            return here.from
        elseif sealed(at) then
            continue
        end
        local roof = berths.cell(instance, route.placement, hull, here.across, here.along, 1)
        if not roof or not (covered(roof) or sealed(roof)) or not covered(at) then
            return at
        end
        for _, step in STEPS do
            local across, along = here.across + step.across, here.along + step.along
            local key = `{across},{along}`
            if not seen[key] then
                seen[key] = true
                queue[#queue + 1] = { across = across, along = along, from = at }
            end
        end
    end
    return nil
end

return table.freeze(holes)
