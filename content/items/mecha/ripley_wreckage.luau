local physical_profiles = require("@lib/physical_profiles")
-- Wreckage left behind when an APLU MK-I "Ripley" hits 0 integrity.
-- Pinned tgstation 5ee81d694bd1f15bb4f39e3da49918ead35de4ca:
--   code/modules/vehicles/mecha/mecha_wreckage.dm:164-166.
return {
    id = "ripley_wreckage",
    category = "materials/debris",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.ripley_wreckage.name",
    name = "ripley wreckage",
    sprite = "ripley_broken",
    examine = { flavor = "The twisted remains of a Ripley exosuit." },
}
