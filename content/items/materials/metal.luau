local action_rules = require("@lib/action_rules")
local material_build = require("@lib/material_build")
local physical_profiles = require("@lib/physical_profiles")

-- Metal sheets, the structural material. Self-use opens the pack-driven build
-- roster (`lib/material_build.luau`); unarmed clicks follow direct structure
-- transitions under `tfs/content/structures/`.
local content = {
    id = "metal",
    category = "materials/sheets",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.metal.name",
    name = "metal sheets",
    sprite = "metal",
    inhand_sprite = { "held_metal_l", "held_metal_r" },
    -- A stack sounds like the material it is. tg sheets.dm:18-19.
    pickup_sound = "metal_pickup",
    drop_sound = "metal_drop",
    stack = 30,
    -- 1.0 cm rolled steel plate (7870 kg/m3, CRC Handbook); two sheets plate a 157 kg/m2 `wall`.
    shielding = { { material = "steel", kg_per_m2 = 78 } },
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
