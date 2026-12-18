-- Rotary ice-pig launcher for clearing solid clogs from exposed pipenets and
-- opted-in matter containers in repeating work cycles.
local physical_profiles = require("@lib/physical_profiles")
local phase_flush = require("@lib/matter/phase_flush")
local phase_flush_policy = require("@lib/matter/phase_flush_policy")

local content = {
    id = "solid_scrubber",
    category = "atmos/tools",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.solid_scrubber.name",
    name = "solid scrubber",
    sprite = "solid_scrubber",
    inhand_sprite = { "held_solid_scrubber_l", "held_solid_scrubber_r" },
    slot = "belt",
    worn_sprite = "worn_solid_scrubber",
    stowed_sprite = "belt_solid_scrubber",
    pickup_sound = "rpd_pickup",
    drop_sound = "rpd_drop",
    hint_tags = { phase_flush_policy.TOOL_TAG },
    states = { "idle", "active" },
    state = "idle",
    state_sprites = {
        idle = "solid_scrubber",
        active = "solid_scrubber_on",
    },
    actions = {
        phase_flush_policy.pipe_action("pig"),
    },
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    phase_flush.attach_tool(script_definition, phase_flush_policy.TOOLS.solid_scrubber)
end

return content
