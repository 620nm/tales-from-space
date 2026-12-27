-- A conveyor belt, tg code/modules/recycling/conveyor.dm. Tiles join end to
-- end and bend by themselves; the joined run is one device on one plug, and
-- each tile bills its own share. It runs as soon as it has power, until a
-- control joined to it says otherwise. Everything loose on it rides: the one
-- rule names no passengers.
local assembly = require("@lib/assembly")
local belt = require("@lib/process/belt")
local ui_label = require("@lib/ui_label")

return {
    id = belt.ID,
    entity_class = "installed",
    -- Over the deck and its decals, under items, bodies and machines.
    visual_layer = "floor_fixture",
    name_label = "lunatic/tfs:entity.conveyor_belt.name",
    name = "conveyor belt",
    sprite = "belt_stopped_s_n",
    script = belt.ID,
    occupancy = {},
    -- What a hand sets on a belt lands where it was put (conveyor.dm:334-336).
    surface = true,
    facings = { "north", "east", "south", "west" },
    run = {
        group = "conveyor_belt",
        sprites = {
            stopped = "belt_stopped",
            forward = "belt_forward",
            reverse = "belt_reverse",
            -- Four frames of four pixels: half a tile a loop.
            loop_tiles = 0.5,
        },
    },
    conveyance = {
        rules = { { toward = "run", seconds_per_tile = belt.STOCK_SECONDS } },
        needs_gravity = true,
        while_powered = true,
        running = true,
    },
    properties = belt.properties(),
    energy_network = "power",
    corded = true,
    -- BASE_MACHINE_IDLE_CONSUMPTION, code/__DEFINES/machines.dm:35.
    draw_w = 100,
    link = {
        role = "hub",
        device_link_interface = true,
        class = belt.CLASS,
        accepts = { belt.CONTROL_CLASS },
        radius = belt.CONTROL_RADIUS,
        capacity = belt.MAX_CONTROLS,
    },
    examine = {
        flavor = "A ribbed rubber belt over steel rollers. It bends to meet its neighbors.",
    },
    gestures = { "secondary" },
    interaction_labels = {
        secondary = { label = "lunatic/tfs:ui.affordance.turn_belt_back" },
    },
    actions = {
        {
            id = "turn_belt",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.turn_belt",
            held = { fact = "held.proto", value = "wrench" },
            uses_held = true,
            suggest = true,
            suggest_implement = { item = "wrench" },
        },
    },
    build = {
        sound = "smash",
        on = { "component:station_base" },
        with = { belt_stack = 1 },
        secs = 0.0,
        done = "lunatic/tfs:entity.conveyor_belt.build.done",
    },
    transitions = {
        {
            sound = "crowbar_pry",
            tool = "crowbar",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.pry_belt")),
            -- conveyor.dm:343.
            secs = 4.0,
            gone = true,
            yields = { belt_stack = 1 },
            start = "lunatic/tfs:entity.conveyor_belt.remove.start",
            done = "lunatic/tfs:entity.conveyor_belt.remove.done",
        },
    },
}
