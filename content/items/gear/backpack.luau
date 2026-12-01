local physical_profiles = require("@lib/physical_profiles")
-- The humble backpack: seven slots of anything, worn on the back.
return {
    id = "backpack",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.backpack.name",
    name = "backpack",
    sprite = "backpack",
    inhand_sprite = { "held_backpack_l", "held_backpack_r" },
    -- tg backpack.dm:26-27.
    pickup_sound = "backpack_pickup",
    drop_sound = "backpack_drop",
    slot = "back",
    storage = { seat = "storage" },
    seats = { storage = { layout = "list", cap = 7 } },
    worn_sprite = "worn_backpack",
}
