local physical_profiles = require("@lib/physical_profiles")

-- What the crusher leaves of a load (`content/fixtures/process/crusher.luau`). It is
-- as flat as the ram gets anything, so a second stroke changes nothing.
return {
    id = "crushed_scrap",
    category = "materials/debris",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.crushed_scrap.name",
    name = "crushed scrap",
    sprite = "crushed_scrap",
    pickup_sound = "metal_pickup",
    drop_sound = "metal_drop",
    examine = {
        flavor = "A dense, jagged wafer. Whatever it was, it is not that now.",
    },
}
