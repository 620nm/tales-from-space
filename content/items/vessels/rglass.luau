local action_rules = require("@lib/action_rules")
local material_build = require("@lib/material_build")
local physical_profiles = require("@lib/physical_profiles")
-- Reinforced glass: the same pane with rods run through it. Set into a
-- grille it makes a window that takes real work to get back out --
-- unscrewed before it can be pried, which is the whole point of putting
-- it between you and whatever is on the other side.
--
-- Fusing a sheet of glass to a rod by hand is tg's recipe and is not
-- expressible yet: it is item-on-item, and every step this engine
-- understands targets a TILE. Until that seam exists, reinforced glass
-- is stocked, not made. Self-use opens the pack-driven build roster
-- (`lib/material_build.luau`).
local content = {
    id = "rglass",
    category = "materials/sheets",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.rglass.name",
    name = "reinforced glass sheets",
    sprite = "rglass",
    inhand_sprite = { "held_rglass_l", "held_rglass_r" },
    -- Rods in it or not, it is still a pane. tg glass.dm:112-113.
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
