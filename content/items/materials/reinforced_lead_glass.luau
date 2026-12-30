local action_rules = require("@lib/action_rules")
local material_build = require("@lib/material_build")
local physical_profiles = require("@lib/physical_profiles")
-- Reinforced lead-silicate glass sheets with embedded rods for shielded
-- windows. Self-use opens the pack-driven build roster (`lib/material_build.luau`).
local content = {
    id = "reinforced_lead_glass",
    category = "materials/sheets",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.reinforced_lead_glass.name",
    name = "reinforced lead glass sheets",
    sprite = "reinforced_lead_glass",
    inhand_sprite = { "held_reinforced_lead_glass_l", "held_reinforced_lead_glass_r" },
    pickup_sound = "glass_pickup",
    drop_sound = "glass_drop",
    stack = 50,
    -- 25 mm high-lead shielding glass (5100 kg/m3) + embedded steel rod lattice (20 kg/m2).
    shielding = {
        { material = "lead_glass", kg_per_m2 = 128 },
        { material = "steel", kg_per_m2 = 20 },
    },
    -- An armed recipe is built over what lies there (lib/material_build.luau).
    acts_on_items = true,
    examine = {
        flavor = "Heavy amber lead-silicate glass sheets with embedded reinforcing rods for high-integrity radiation shielding.",
    },
    interaction_labels = {
        self = { label = "lunatic/tfs:ui.affordance.view_interface" },
    },
    actions = {
        action_rules.self_use("view_interface"),
    },
}

if sim ~= nil then
    material_build.attach(content.id)
end

return content
