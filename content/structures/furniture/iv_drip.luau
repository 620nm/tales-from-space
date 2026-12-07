-- A loose, unpowered stand for an IV vessel and line.
-- tg: code/game/machinery/iv_drip.dm:14-21.
local dock = require("@lib/dock")
local dock_panel = require("@lib/dock_panel")
local native_panel = require("@lib/native_panel")

return {
    id = "iv_drip",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.iv_drip.name",
    name = "IV drip",
    sprite = "iv_drip",
    examine = {
        flavor = "An unpowered stand holds a docked vessel for an IV line.",
    },
    occupancy = {},
    loose = true,
    states = {
        "iv_drip_injectidle",
        "iv_drip_injecting",
        "iv_drip_donateidle",
        "iv_drip_donating",
    },
    state_sprites = {
        iv_drip_injectidle = "iv_drip_injectidle",
        iv_drip_injecting = "iv_drip_injecting",
        iv_drip_donateidle = "iv_drip_donateidle",
        iv_drip_donating = "iv_drip_donating",
    },
    motion_response = {
        mass = 5.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.35,
        public_contacts = true,
    },
    seats = { dock = { shows = true, accepts = { tags = { "vessel" } } } },
    chem = {
        seat = "dock",
        device = "slot",
    },
    properties = dock_panel.properties("slot"),
    actions = {
        dock.action(),
        native_panel.action({ protos = { "wrench" }, tags = { "vessel" } }),
        {
            id = "deconstruct",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.iv_drip.deconstruct",
            held = { fact = "held.proto", value = "wrench" },
            uses_held = true,
        },
    },
    script = "iv_drip",
}
