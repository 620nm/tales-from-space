-- Chief Engineer four-mode phase lance: cycles pig (solid), bilge (liquid),
-- bleed (gas), and vacuum (all phases concurrently) across exposed pipenets
-- and opted-in matter containers.
local physical_profiles = require("@lib/physical_profiles")
local item_actions = require("@lib/item_actions")
local phase_flush = require("@lib/matter/phase_flush")
local phase_flush_policy = require("@lib/matter/phase_flush_policy")

local CYCLE_LABEL = "lunatic/tfs:ui.affordance.cycle_phase_mode"

local content = {
    id = "phase_lance",
    category = "atmos/tools",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.phase_lance.name",
    name = "phase lance",
    sprite = "phase_lance_pig",
    inhand_sprite = { "held_phase_lance_pig_l", "held_phase_lance_pig_r" },
    slot = "belt",
    worn_sprite = "worn_phase_lance_pig",
    stowed_sprite = "belt_phase_lance",
    pickup_sound = "rpd_pickup",
    drop_sound = "rpd_drop",
    hint_tags = { phase_flush_policy.TOOL_TAG },
    modes = #phase_flush_policy.LANCE_MODES,
    mode = 0,
    gestures = { "secondary" },
    interaction_labels = {
        self = { label = CYCLE_LABEL },
        secondary = { label = CYCLE_LABEL },
    },
    states = {
        "pig",
        "pig_active",
        "bilge",
        "bilge_active",
        "bleed",
        "bleed_active",
        "vacuum",
        "vacuum_active",
    },
    state = "pig",
    state_sprites = {
        pig = {
            world = "phase_lance_pig",
            inhand = { "held_phase_lance_pig_l", "held_phase_lance_pig_r" },
            worn = "worn_phase_lance_pig",
        },
        pig_active = {
            world = "phase_lance_pig_on",
            inhand = { "held_phase_lance_pig_l", "held_phase_lance_pig_r" },
            worn = "worn_phase_lance_pig",
        },
        bilge = {
            world = "phase_lance_bilge",
            inhand = { "held_phase_lance_bilge_l", "held_phase_lance_bilge_r" },
            worn = "worn_phase_lance_bilge",
        },
        bilge_active = {
            world = "phase_lance_bilge_on",
            inhand = { "held_phase_lance_bilge_l", "held_phase_lance_bilge_r" },
            worn = "worn_phase_lance_bilge",
        },
        bleed = {
            world = "phase_lance_bleed",
            inhand = { "held_phase_lance_bleed_l", "held_phase_lance_bleed_r" },
            worn = "worn_phase_lance_bleed",
        },
        bleed_active = {
            world = "phase_lance_bleed_on",
            inhand = { "held_phase_lance_bleed_l", "held_phase_lance_bleed_r" },
            worn = "worn_phase_lance_bleed",
        },
        vacuum = {
            world = "phase_lance_vacuum",
            inhand = { "held_phase_lance_vacuum_l", "held_phase_lance_vacuum_r" },
            worn = "worn_phase_lance_vacuum",
        },
        vacuum_active = {
            world = "phase_lance_vacuum_on",
            inhand = { "held_phase_lance_vacuum_l", "held_phase_lance_vacuum_r" },
            worn = "worn_phase_lance_vacuum",
        },
    },
    actions = phase_flush_policy.lance_actions(),
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    phase_flush.attach_tool(script_definition, phase_flush_policy.TOOLS.phase_lance)
    script_definition:handle(
        "interaction.use",
        { kind = "replace", route = "self" },
        phase_flush.cycle_lance_mode
    )
    item_actions.attach(script_definition, {
        id = content.id,
        sprite = content.sprite,
        label = "lunatic/tfs:ui.actions.phase_lance",
    }, phase_flush.cycle_lance_mode)
end

return content
