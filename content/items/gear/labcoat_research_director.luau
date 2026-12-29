local physical_profiles = require("@lib/physical_profiles")
-- tg /obj/item/clothing/suit/toggle/labcoat/research_director
-- (code/modules/clothing/suits/labcoat.dm:171-177). TfS does not yet model
-- its bio, fire or acid armor, so this file claims no protection.
return {
    id = "labcoat_research_director",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.labcoat_research_director.name",
    name = "research director's labcoat",
    sprite = "labcoat_research_director",
    slot = "suit",
    worn_sprite = "worn_labcoat_research_director",
    -- Cloth, from tg's plain-suit parent (_suits.dm:15-16).
    pickup_sound = "cloth_pickup",
    drop_sound = "cloth_drop",
}
