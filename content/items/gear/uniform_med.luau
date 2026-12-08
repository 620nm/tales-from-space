local physical_profiles = require("@lib/physical_profiles")
return {
    id = "uniform_med",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.uniform_med.name",
    name = "medical scrubs",
    sprite = "uniform_med",
    slot = "uniform",
    worn_sprite = "worn_uniform_med",
    -- Cloth, on every jumpsuit. tg _under.dm:15-16.
    pickup_sound = "cloth_pickup",
    drop_sound = "cloth_drop",
}
