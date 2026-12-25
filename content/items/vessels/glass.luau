local action_rules = require("@lib/action_rules")
local material_build = require("@lib/material_build")
local physical_profiles = require("@lib/physical_profiles")
-- Glass sheets. Unarmed clicks glaze a grille; self-use opens the pack-driven
-- build roster (`lib/material_build.luau`) for directional windows.
local content = {
    id = "glass",
    category = "materials/sheets",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.glass.name",
    name = "glass sheets",
    sprite = "glass",
    inhand_sprite = { "held_glass_l", "held_glass_r" },
    -- tg glass.dm:35-36.
    pickup_sound = "glass_pickup",
    drop_sound = "glass_drop",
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
