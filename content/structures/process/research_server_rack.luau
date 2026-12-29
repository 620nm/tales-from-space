-- Research Server Rack: ten-bay elastic-power structure with E/W pipe cooling
-- ports (`chamber` collar) and independent socketed Research Server blades.
local look = require("@lib/research/server_rack_look")
local server_rack = require("@lib/research/server_rack")

local seats: { [string]: { [string]: any } } = {}
local slots: { [string]: { seat: string } } = {}
for bay = 1, server_rack.BAY_COUNT do
    local name = "bay_" .. tostring(bay)
    seats[name] = {
        accepts = { tags = { "research_server" } },
        placed = true,
        label = "lunatic/tfs:research.bay." .. tostring(bay),
    }
    slots[name] = { seat = name }
end

return {
    id = "research_server_rack",
    entity_class = "installed",
    name_label = "lunatic/tfs:entity.research_server_rack.name",
    name = "Research Server Rack",
    sprite = "research_server_rack",
    visual_layer = "fixture",
    script = "research_server_rack",
    occupancy = { "machine" },
    energy_network = "power",
    load_class = "equipment",
    corded = true,
    elastic_draw = true,
    draw_w = 0,
    link = {
        device_link_interface = true,
        role = "endpoint",
        auto_join = "wire",
        class = "research",
    },
    -- Stands east wherever it is put; only a ship that lands another way turns it.
    facings = { "east", "south", "west", "north" },
    default_props = { dir = "east" },
    seats = seats,
    slots = slots,
    appearance = { layers = look.layers() },
    properties = {
        draw_w = { read = { "panel", "script" }, write = { "script" } },
        delivered_w = { read = { "panel", "script" } },
        power_satisfaction = { read = { "panel", "script" } },
    },
    actions = {
        {
            id = "insert_server",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.insert_server",
            held = { fact = "held.tag", value = "research_server" },
            uses_held = true,
        },
        {
            id = "open_panel",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.view_interface",
            held = { fact = "held.present", value = "false" },
        },
    },
    atmos = {
        conduit = "pipe",
        channel = "l3",
        port_channels = { "l3", "l3" },
        ports = "binary",
        fuse = "switch",
        on = true,
        port_volume_l = 200,
        powered = false,
        fixed_body = true,
        joined_stubs = true,
        mouth_cap = "chamber",
    },
    examine = {
        flavor = "A ten-bay rack wired for elastic power and side-mounted east-west cooling pipes.",
    },
}
