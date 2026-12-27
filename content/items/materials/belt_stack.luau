-- Conveyor belt, by the length, tg /obj/item/stack/conveyor
-- (code/modules/recycling/conveyor.dm:647-690). A click on the deck lays one
-- running toward the builder; a click on a belt lays the next one where that
-- belt points, running the same way.
local action_rules = require("@lib/action_rules")
local belt = require("@lib/process/belt")
local physical_profiles = require("@lib/physical_profiles")

local content = {
    id = "belt_stack",
    category = "materials/sheets",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.belt_stack.name",
    name = "conveyor belt assembly",
    sprite = "belt_stack",
    inhand_sprite = { "held_rods_l", "held_rods_r" },
    stack = 30,
    examine = {
        flavor = "Lengths of belt with their rollers folded in. Laid on the deck, one runs toward whoever laid it.",
    },
}

content.actions = {
    action_rules.primary("extend_belt", action_rules.fact("target.proto", belt.ID)),
    action_rules.primary("lay_belt", action_rules.underfoot_tile()),
}

type Compass = "north" | "south" | "east" | "west"

local STEP: { [string]: { x: number, y: number } } = {
    north = { x = 0, y = -1 },
    south = { x = 0, y = 1 },
    east = { x = 1, y = 0 },
    west = { x = -1, y = 0 },
}
table.freeze(STEP)

-- The way from `at` to a builder standing off it. tg answers a diagonal with
-- a bent piece; a belt here bends by itself, so a corner reads as the column.
local function toward(actor: Handle, at: TileAddress): Compass?
    local from = actor.tile
    if from == nil or (from.x == at.x and from.y == at.y) then
        return nil
    end
    local dx, dy = from.x - at.x, from.y - at.y
    if math.abs(dx) > math.abs(dy) then
        return if dx > 0 then "east" else "west"
    end
    return if dy > 0 then "south" else "north"
end

local function lay(ev: InteractionUsePayload): boolean | { [string]: any }
    local target = ev.target
    local at: TileAddress? = ev.at
    local facing: string? = nil
    if target ~= nil and target.prototype == belt.ID then
        local own = target.tile
        facing = target.facing or "north"
        local step = STEP[facing]
        at = if own ~= nil then sim.map_tile(own, own.x + step.x, own.y + step.y, own.z) else nil
    elseif target ~= nil and target.tile == nil then
        return { replaced = false }
    elseif at ~= nil then
        facing = toward(ev.actor, at)
        if facing == nil then
            return { refused = "lunatic/tfs:items.belt_stack.underfoot" }
        end
    end
    if at == nil or facing == nil then
        return { refused = "lunatic/tfs:items.belt_stack.no_room" }
    end
    -- The engine asks reach, footing and room, says why not, and spends one.
    sim.construction.place({
        actor = ev.actor,
        material = ev.subject,
        structure = belt.ID,
        at = at,
        facing = facing,
    })
    return true
end

if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:belt_stack", { prototype = content.id })
    behavior:handle("interaction.use", { kind = "replace", route = "use" }, lay)
end

return content
