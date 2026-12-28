local physical_profiles = require("@lib/physical_profiles")
-- tg /obj/item/clothing/suit/toggle/labcoat/science
-- (code/modules/clothing/suits/labcoat.dm:137-143). TfS does not yet model
-- its substance spill armor, so this file claims no protection.
return {
    id = "labcoat_scientist",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.labcoat_scientist.name",
    name = "scientist's labcoat",
    sprite = "labcoat_scientist",
    slot = "suit",
    worn_sprite = "worn_labcoat_scientist",
    -- Cloth, from tg's plain-suit parent (_suits.dm:15-16).
    pickup_sound = "cloth_pickup",
    drop_sound = "cloth_drop",
}
