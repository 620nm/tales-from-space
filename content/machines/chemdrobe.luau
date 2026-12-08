-- ChemDrobe, tg's chemistry wardrobe
-- (`/obj/machinery/vending/wardrobe/chem_wardrobe`,
-- code/modules/vending/wardrobes.dm:600-629). Shares `script = "vendor"`
-- (`content/fixtures/vendor.luau`); its shelf catalog lives in
-- `content/lib/vending_shelves.luau`.
return {
    id = "chemdrobe",
    category = "vending",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.chemdrobe.name",
    name = "ChemDrobe",
    sprite = "chemdrobe",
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
