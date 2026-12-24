local physical_profiles = require("@lib/physical_profiles")
-- What a gib leaves of a body of flesh beside its organs and parts
-- (`lib/body_ops.luau`).
return {
    id = "remains",
    category = "materials/debris",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.remains.name",
    name = "remains",
    sprite = "remains",
    volume_ml = 50,
    contents = { water = 0.125 },
}
