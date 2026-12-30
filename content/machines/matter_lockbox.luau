-- Passive vault storage. The four fitted bins share the sheet capacity.
local assembly = require("@lib/assembly")
local native_panel = require("@lib/native_panel")
local buildables = require("@lib/vault/buildables")
local stock = require("@lib/vault/stock")

return {
    id = "matter_lockbox",
    category = "fabrication",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.matter_lockbox.name",
    name = "matter lockbox",
    sprite = "matter_lockbox_standalone",
    appearance = {
        layers = {
            "matter_lockbox_left",
            "matter_lockbox_right",
            "matter_lockbox_end_left",
            "matter_lockbox_end_right",
            "matter_lockbox_middle",
            "matter_lockbox_inner_left",
            "matter_lockbox_inner_right",
            "matter_lockbox_between",
        },
    },
    occupancy = { "machine" },
    seats = { parts = { layout = "list", cap = 4 } },
    parts = { seat = "parts", slots = { "bin", "bin", "bin", "bin" } },
    properties = native_panel.parts_properties(),
    resources = stock.stores(stock.BOX_CAP),
    script = "matter_lockbox",
    actions = buildables.actions("lockbox"),
    states = assembly.MACHINE_STATES,
    transitions = assembly.machine_disassembly("machine_frame", "boarded"),
}
