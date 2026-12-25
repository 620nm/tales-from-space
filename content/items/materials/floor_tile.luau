local action_rules = require("@lib/action_rules")
local material_build = require("@lib/material_build")
local physical_profiles = require("@lib/physical_profiles")

-- Floor tiles. Self-use opens the pack-driven build roster
-- (`lib/material_build.luau`); unarmed clicks follow direct turf transitions
-- under `tfs/content/structures/`.
local content = {
    id = "floor_tile",
    category = "materials/tiles",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.floor_tile.name",
    name = "floor tiles",
    sprite = "floor_tile",
    inhand_sprite = { "held_floor_tile_l", "held_floor_tile_r" },
    -- tg /obj/item/stack/tile max_amount (tile_types.dm:19); every floor
    -- tile item takes it.
    stack = 60,
    -- An armed recipe is built over what lies there (lib/material_build.luau).
    acts_on_items = true,
    -- Tiles arrive crooked. tg jitters every tile stack by +/-3 in its
    -- own `Initialize` (code/game/objects/items/stacks/tiles/
    -- tile_types.dm:35-36).
    scatter = 3,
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
