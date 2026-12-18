-- Headspace vapor relief tool for bleeding gas and suspended particles from
-- exposed pipenets and opted-in matter containers in repeating work cycles.
local physical_profiles = require("@lib/physical_profiles")
local phase_flush = require("@lib/matter/phase_flush")
local phase_flush_policy = require("@lib/matter/phase_flush_policy")

local content = {
    id = "gas_bleeder",
    category = "atmos/tools",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.gas_bleeder.name",
    name = "gas bleeder",
    sprite = "gas_bleeder",
    inhand_sprite = { "held_gas_bleeder_l", "held_gas_bleeder_r" },
    slot = "belt",
    worn_sprite = "worn_gas_bleeder",
    stowed_sprite = "belt_gas_bleeder",
    pickup_sound = "rpd_pickup",
    drop_sound = "rpd_drop",
    hint_tags = { phase_flush_policy.TOOL_TAG },
    states = { "idle", "active" },
    state = "idle",
    state_sprites = {
        idle = "gas_bleeder",
        active = "gas_bleeder_on",
    },
    actions = {
        phase_flush_policy.pipe_action("bleed"),
    },
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    phase_flush.attach_tool(script_definition, phase_flush_policy.TOOLS.gas_bleeder)
end

return content
