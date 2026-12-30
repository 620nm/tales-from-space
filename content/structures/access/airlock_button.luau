-- A mounted request endpoint; the joined host's guest decides what a press means.
local ui_label = require("@lib/ui_label")

return {
    id = "airlock_button",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.airlock_button.name",
    name = "button",
    sprite = "airlock_button",
    mount = true,
    script = "airlock_button",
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
    -- It joins the nearest access point or area box by itself, by radio. No
    -- program answers it until somebody joins it to the program's host.
    link = {
        device_link_interface = true,
        role = "endpoint",
        auto_join = "nearest",
        class = "control_button",
    },
    appearance = {
        mounted = {
            north = "airlock_button_n",
            south = "airlock_button_s",
            east = "airlock_button_e",
            west = "airlock_button_w",
        },
    },
    build = {
        sound = "smash",
        on = { "component:wall", "component:reinforced_wall", "component:lead_wall" },
        with = { airlock_button_fitting = 1 },
        secs = 2.0,
        start = "lunatic/tfs:entity.airlock_button.build.start",
        done = "lunatic/tfs:entity.airlock_button.build.done",
    },
    transitions = {
        {
            sound = "smash",
            tool = "screwdriver",
            secs = 2.0,
            gone = true,
            yields = { airlock_button_fitting = 1 },
            start = "lunatic/tfs:entity.airlock_button.remove.start",
            done = "lunatic/tfs:entity.airlock_button.remove.done",
        },
    },
}
