-- tg _maps/shuttles/cargo/cargo_box.dmm:78-90 stacks the two controls on one face.
local ui_label = require("@lib/ui_label")

return {
    id = "loading_buttons",
    name_label = "lunatic/tfs:entity.loading_buttons.name",
    name = "Loading Doors",
    entity_class = "installed",
    visual_layer = "fixture",
    occupancy = {},
    sprite = "loading_buttons",
    mount = true,
    appearance = {
        mounted = {
            north = "loading_buttons_n",
            south = "loading_buttons_s",
            east = "loading_buttons_e",
            west = "loading_buttons_w",
        },
    },
    link = {
        device_link_interface = true,
        role = "hub",
        capacity = 2,
        radius = 2,
        accepts = { "barrier" },
    },
    script = "loading_buttons",
    actions = {
        {
            id = "press",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.press",
            held = { fact = "held.present", value = "false" },
            needs = ui_label.pack("lunatic/tfs:entity.airlock_button.hand_full"),
        },
    },
}
