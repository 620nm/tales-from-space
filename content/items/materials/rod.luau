local action_rules = require("@lib/action_rules")
local material_build = require("@lib/material_build")
local physical_profiles = require("@lib/physical_profiles")

-- Metal rods. Self-use opens the pack-driven build roster
-- (`lib/material_build.luau`).
local content = {
    id = "rod",
    category = "materials/sheets",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.rod.name",
    name = "metal rods",
    sprite = "rods",
    inhand_sprite = { "held_rods_l", "held_rods_r" },
    -- Picked up as rods, dropped as metal — tg's own asymmetry, and not
    -- an oversight here: there is no iron_rod_drop file to name
    -- (rods.dm:42-43).
    pickup_sound = "rod_pickup",
    drop_sound = "metal_drop",
    stack = 50,
    -- An armed recipe is built over what lies there (lib/material_build.luau).
    acts_on_items = true,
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
