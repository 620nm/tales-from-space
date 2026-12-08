-- YouTool vending machine (`/obj/machinery/vending/tool`, vending/youtool.dm).
-- Shares `script = "vendor"` (`content/fixtures/vendor.luau`); its shelf
-- catalog lives in `content/lib/vending_shelves.luau`.
return {
    id = "tool_vendor",
    category = "vending",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.tool_vendor.name",
    name = "YouTool vending machine",
    sprite = "tool_vendor",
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
