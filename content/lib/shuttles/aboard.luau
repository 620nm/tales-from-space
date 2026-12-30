-- What scripts remember about the tiles of a ship, moved along with it. The engine
-- carries all that stands or lies aboard, and the place a waiting task acts
-- from. A tile a script keeps in a table of its own still names the old place,
-- and a direction in a field of the pack's still points the old way.
local airlock_electronics = require("@lib/access/airlock_electronics")
local berths = require("@lib/shuttles/berths")
local bloodshed = require("@lib/bloodshed")
local ignition = require("@lib/ignition")
local paper_plane = require("@lib/paper_plane")
local quarter_turns = require("@lib/quarter_turns")
local sides = require("@lib/access/windoor_sides")

local aboard = {}

type TurnRule = { prototype: string, turn: (thing: Handle, quarters: number) -> () }
type TurnGroup = { rule: TurnRule, things: { Handle } }

-- Every thing whose own fields name a direction, and what turns them.
local function turn_leaf(leaf: Handle, quarters: number): ()
    sides.turn(leaf, quarters)
    airlock_electronics.turn(leaf, quarters)
end
local TURNED: { TurnRule } = {
    { prototype = "windoor", turn = turn_leaf },
    { prototype = "windoor_secure", turn = turn_leaf },
    { prototype = "windoor_assembly", turn = airlock_electronics.turn },
    { prototype = "windoor_assembly_anchored", turn = airlock_electronics.turn },
    { prototype = paper_plane.PAPER_ID, turn = paper_plane.carry },
}
table.freeze(TURNED)

-- How many quarters clockwise the ship turned between two berths.
local function quarters_between(from: berths.Frame, to: berths.Frame): number
    local x, y = from.aft_x, from.aft_y
    for quarters = 0, 3 do
        if x == to.aft_x and y == to.aft_y then
            return quarters
        end
        x, y = quarter_turns.step(x, y, 1)
    end
    return 0
end

-- Call in the tick the ship has moved, before anything of these runs again.
function aboard.carry(hull: berths.Hull, from: berths.Frame, to: berths.Frame): ()
    local function moved(at: TileAddress): TileAddress?
        return berths.carry(hull, from, to, at)
    end
    ignition.carry(moved)
    bloodshed.carry(moved)
    local quarters = quarters_between(from, to)
    local reach = berths.reach(hull)
    local middle = berths.middle(hull, to)
    -- Finish both levels before turning the first fixture.
    local groups: { TurnGroup } = {}
    for level = 0, 1 do
        local center = if level == 0 then middle
            elseif middle then sim.map_tile(middle, middle.x, middle.y, middle.z + level)
            else nil
        if center then
            for _, rule in TURNED do
                -- A plane still clears its surfed tiles on a straight move.
                if quarters == 0 and rule.prototype ~= paper_plane.PAPER_ID then
                    continue
                end
                local matches = sim.query.things({
                    center = center,
                    shape = { circle = { radius = reach } },
                    filter = { placement = "placed", prototype = rule.prototype },
                })
                if matches.cut_short or matches.next_cursor then
                    return
                end
                if #matches.rows > 0 then
                    groups[#groups + 1] = { rule = rule, things = matches.rows }
                end
            end
        end
    end
    for _, group in groups do
        for _, thing in group.things do
            local at = thing.tile
            if at and berths.carry(hull, to, to, at) then
                group.rule.turn(thing, quarters)
            end
        end
    end
end

return table.freeze(aboard)
