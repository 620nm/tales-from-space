-- Whether the air aboard a ship can get out past its hull. Looked at when somebody
-- asks the controls and once before a launch (call.luau), never on a clock.
local berths = require("@lib/shuttles/berths")

local holes = {}

-- A tile still to look at, and the one it was reached from.
type Step = { across: number, along: number, from: TileAddress? }

local STEPS: { { read across: number, read along: number } } = {
    { across = 0, along = 1 }, { across = 0, along = -1 }, { across = 1, along = 0 }, { across = -1, along = 0 },
}
table.freeze(STEPS)

-- Panes and walls half taken apart (content/structures/construction/). They stand
-- on the tile as things and hold the air until they are out.
local FRAMES: { [string]: boolean } = {
    window_pane_unsealed = true,
    lead_window_pane_unsealed = true,
    reinforced_window_frame = true,
    reinforced_lead_window_frame = true,
    reinforced_wall_frame = true,
}
table.freeze(FRAMES)

-- A wall, a pane or a shut door. A girder, an open door or the grille of a broken
-- window lets the air through.
local function sealed(at: TileAddress): boolean
    local solidity = sim.solid_at(at, "gas")
    if solidity and solidity.blocking then
        return true
    end
    for _, thing in if solidity then solidity.dense else {} do
        if FRAMES[thing.prototype] then
            return true
        end
    end
    local door = sim.door.at(at)
    return door ~= nil and not door.open
end

local function covered(at: TileAddress): boolean
    local state = sim.tile_state(at)
    return state ~= nil and (state.walkable or state.occupied)
end

-- A grille stands on its floor, though nobody can walk there.
local function floored(at: TileAddress): boolean
    local solidity = sim.solid_at(at, "walk")
    return covered(at) or (solidity ~= nil and solidity.blocking)
end

-- The last tiles aboard before the air gets out, none while the hull holds. It
-- follows the cabin from its panel on, but not into the sleeve of the hatch, which
-- is a door to every side. The way out is past the ship's own tiles, or up where
-- the roof is gone. At rest a hole in the deck is not seen: the ground is its floor.
function holes.find(instance: MapInstance, placement: string): { TileAddress }
    local found: { TileAddress } = {}
    local first: Step = { across = berths.PANEL.across, along = berths.PANEL.along }
    local seen: { [string]: boolean } = { ["0,0"] = true, ["0,1"] = true, [`{first.across},{first.along}`] = true }
    local queue: { Step } = { first }
    local next_index = 1
    while queue[next_index] do
        local here = queue[next_index]
        next_index += 1
        local at = berths.cell(instance, placement, here.across, here.along, 0)
        if not at then
            found[#found + 1] = here.from
            continue
        elseif sealed(at) then
            continue
        end
        local roof = berths.cell(instance, placement, here.across, here.along, 1)
        if not roof or not (covered(roof) or sealed(roof)) or not floored(at) then
            found[#found + 1] = at
            continue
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
    return found
end

return table.freeze(holes)
