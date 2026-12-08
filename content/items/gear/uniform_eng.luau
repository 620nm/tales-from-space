local physical_profiles = require("@lib/physical_profiles")
return {
    id = "uniform_eng",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.uniform_eng.name",
    name = "engineering jumpsuit",
    sprite = "uniform_eng",
    slot = "uniform",
    worn_sprite = "worn_uniform_eng",
    -- Cloth, on every jumpsuit. tg _under.dm:15-16.
    pickup_sound = "cloth_pickup",
    drop_sound = "cloth_drop",
}
