-- Recovered sheets wait in the local store for the vault conveyor.
local assembly = require("@lib/assembly")
local buildables = require("@lib/vault/buildables")
local stock = require("@lib/vault/stock")

return {
    id = "recycler",
    category = "fabrication",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.recycler.name",
    name = "recycler",
    sprite = "recycler",
    appearance = { layers = { "recycler_active" } },
    occupancy = { "machine" },
    properties = {
        draw_w = { read = { "panel", "script" }, write = { "script" } },
    },
    resources = stock.stores(stock.ENDPOINT_CAP),
    corded = true,
    energy_network = "power",
    load_class = "equipment",
    draw_w = 50,
    link = {
        device_link_interface = true,
        role = "endpoint",
        auto_join = "wire",
        class = "research",
    },
    script = "recycler",
    actions = buildables.actions("recycler"),
    states = assembly.MACHINE_STATES,
    transitions = assembly.machine_disassembly("machine_frame", "boarded"),
}
