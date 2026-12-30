-- The key fitted to the frame selects the department this lathe serves.
local assembly = require("@lib/assembly")
local buildables = require("@lib/vault/buildables")
local stock = require("@lib/vault/stock")

return {
    id = "department_lathe",
    category = "fabrication",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.department_lathe.name",
    name = "department lathe",
    sprite = "department_lathe",
    appearance = {
        layers = {
            "department_lathe_engineering",
            "department_lathe_medical",
            "department_lathe_security",
            "department_lathe_command",
            "department_lathe_active",
        },
    },
    occupancy = { "machine" },
    seats = { parts = { layout = "list", cap = 1 } },
    parts = { seat = "parts", slots = { "encryption" } },
    properties = {
        parts = { read = { "panel", "script" } },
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
    script = "department_lathe",
    actions = buildables.actions("lathe"),
    states = assembly.MACHINE_STATES,
    transitions = assembly.machine_disassembly("machine_frame", "boarded"),
}
