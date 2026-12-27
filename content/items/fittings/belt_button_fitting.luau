local action_rules = require("@lib/action_rules")
local material_build = require("@lib/material_build")
local physical_profiles = require("@lib/physical_profiles")

local content = {
    id = "belt_button_fitting",
    category = "fittings",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.belt_button_fitting.name",
    name = "conveyor button fitting",
    sprite = "airlock_button_off",
    stack = 1,
    -- An armed recipe is built over what lies there (lib/material_build.luau).
    acts_on_items = true,
    inhand_sprite = { "held_id_l", "held_id_r" },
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
