-- The cabin light travels with the panel and needs no connection to the pad.
-- The ship's own generator feeds the panel.
local ui_label = require("@lib/ui_label")

return {
    id = "flight_panel",
    entity_class = "installed",
    visual_layer = "fixture",
    occupancy = { "machine" },
    name_label = "lunatic/tfs:entity.flight_panel.name",
    name = "flight panel",
    sprite = "turbine_computer",
    facings = { "south", "north", "east", "west" },
    states = { "idle", "apron_a", "terminal_a", "apron_b", "terminal_b", "apron_c", "terminal_c" },
    facing_sprites = {
        idle = {
            south = "turbine_computer",
            north = "turbine_computer_n",
            east = "turbine_computer_e",
            west = "turbine_computer_w",
        },
    },
    state_sprites = {
        apron_a = "berth_arrivals",
        terminal_a = "berth_arrivals",
        apron_b = "berth_departures",
        terminal_b = "berth_departures",
        apron_c = "berth_transfer",
        terminal_c = "berth_transfer",
    },
    light = { range = 12, power = 1.0, color = "#D4EDFF" },
    -- Only the helm needs power. A trip goes on without it.
    energy_network = "power",
    load_class = "equipment",
    corded = true,
    script = "flight_panel",
    actions = {
        {
            id = "operate",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.operate_flight_controls",
            held = { fact = "held.present", value = "false" },
            needs = ui_label.pack("lunatic/tfs:lib.shuttle.free_hand"),
        },
    },
}
