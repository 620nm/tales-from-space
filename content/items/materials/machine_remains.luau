local physical_profiles = require("@lib/physical_profiles")
-- What a gib leaves of a robotic body beside its parts (`lib/body_ops.luau`).
return {
    id = "machine_remains",
    category = "materials/debris",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.machine_remains.name",
    name = "mechanical remains",
    sprite = "machine_remains",
}
