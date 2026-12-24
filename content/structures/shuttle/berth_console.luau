-- The placement names the service. Both ends keep the same berth letter.
local ui_label = require("@lib/ui_label")

return {
    id = "berth_console",
    entity_class = "installed",
    visual_layer = "fixture",
    occupancy = { "machine" },
    name_label = "lunatic/tfs:entity.berth_console.name",
    name = "berth console",
    sprite = "berth_arrivals",
    states = { "a", "b", "c" },
    state_sprites = {
        a = "berth_arrivals",
        b = "berth_departures",
        c = "berth_transfer",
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
