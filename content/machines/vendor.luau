-- What a vendor board builds. The frame never knew this; the board
-- named it, and this file says what the name means. Its product shelf
-- lives in `content/lib/vending_shelves.luau` and runs through
-- `content/fixtures/vendor.luau`.
return {
    id = "vendor",
    category = "vending",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.vendor.name",
    name = "Robust Softdrinks vending machine",
    sprite = "vendor",
    sounds = { dispense = "vend" },
    occupancy = { "machine" },
    script = "vendor",
    actions = {
        {
            id = "browse",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.browse_shelf",
        },
        {
            id = "return_empty",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.return_empty",
            held = { fact = "held.proto", value = "bottle" },
            uses_held = true,
            suggest = true,
            suggest_implement = { item = "bottle" },
        },
    },
    corded = true,
}
