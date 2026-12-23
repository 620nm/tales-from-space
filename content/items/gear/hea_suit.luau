local physical_profiles = require("@lib/physical_profiles")
-- The HEA suit (Hazardous Environment Activity): a sealed rust and navy work
-- suit, one half of a pair with its helmet (items/gear/hea_helmet.luau). It
-- keeps a vacuum off the skin only with that helmet on (lib/breathing.luau),
-- as every tg space suit needs its helmet
-- (code/modules/clothing/spacesuits/_spacesuits.dm:4-35,80-110).
return {
    id = "hea_suit",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.hea_suit.name",
    name = "HEA suit",
    sprite = "hea_suit",
    inhand_sprite = { "held_hea_suit_l", "held_hea_suit_r" },
    pickup_sound = "helmet_pickup",
    drop_sound = "helmet_drop",
    slot = "suit",
    worn_sprite = "worn_hea_suit",
    hint_tags = { "sealed_suit" },
    -- tg's HIDEJUMPSUIT, as items/gear/eva_suit.luau has it.
    conceals = { "uniform" },
}
