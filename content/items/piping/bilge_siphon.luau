-- Brass-coupled handheld sump pump for siphoning liquids from exposed pipenets
-- and opted-in matter containers in repeating work cycles.
local physical_profiles = require("@lib/physical_profiles")
local phase_flush = require("@lib/matter/phase_flush")
local phase_flush_policy = require("@lib/matter/phase_flush_policy")

local content = {
    id = "bilge_siphon",
    category = "atmos/tools",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.bilge_siphon.name",
    name = "bilge siphon",
    sprite = "bilge_siphon",
    inhand_sprite = { "held_bilge_siphon_l", "held_bilge_siphon_r" },
    slot = "belt",
    worn_sprite = "worn_bilge_siphon",
    stowed_sprite = "belt_bilge_siphon",
    pickup_sound = "rpd_pickup",
    drop_sound = "rpd_drop",
    hint_tags = { phase_flush_policy.TOOL_TAG },
    states = { "idle", "active" },
    state = "idle",
    state_sprites = {
        idle = "bilge_siphon",
        active = "bilge_siphon_on",
    },
    actions = {
        phase_flush_policy.pipe_action("bilge"),
    },
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    phase_flush.attach_tool(script_definition, phase_flush_policy.TOOLS.bilge_siphon)
end

return content
