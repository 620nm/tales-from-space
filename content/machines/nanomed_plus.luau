-- NanoMed Plus, tg's medbay equipment shelf (`/obj/machinery/vending/medical`,
-- code/modules/vending/medical.dm:1-43). Shares `script = "vendor"`
-- (`content/fixtures/vendor.luau`); its shelf catalog lives in
-- `content/lib/vending_shelves.luau`.
return {
    id = "nanomed_plus",
    category = "vending",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.nanomed_plus.name",
    name = "NanoMed Plus",
    sprite = "nanomed_plus",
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
    },
    corded = true,
}
