-- The state names the site this console serves and, by its letter, the service.
local ui_label = require("@lib/ui_label")

return {
    id = "berth_console",
    entity_class = "installed",
    visual_layer = "fixture",
    occupancy = { "machine" },
    name_label = "lunatic/tfs:entity.berth_console.name",
    name = "berth console",
    sprite = "berth_arrivals",
    states = { "apron_a", "terminal_a", "apron_b", "terminal_b", "apron_c", "terminal_c" },
    state_sprites = {
        apron_a = "berth_arrivals",
        terminal_a = "berth_arrivals",
        apron_b = "berth_departures",
        terminal_b = "berth_departures",
        apron_c = "berth_transfer",
        terminal_c = "berth_transfer",
    },
    light = { range = 6, power = 1.0, color = "#FFE1AD" },
    script = "berth_console",
    actions = {
        {
            id = "operate",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.operate_berth",
            held = { fact = "held.present", value = "false" },
            needs = ui_label.pack("lunatic/tfs:lib.shuttle.free_hand"),
        },
    },
}
