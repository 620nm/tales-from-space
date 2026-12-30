local assembly = require("@lib/assembly")

-- Five sheets box up into a frame that waits for an identity
-- (tg's machine_frame.dm).
return {
    id = "machine_frame",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.machine_frame.name",
    name = "machine frame",
    sprite = "frame",
    occupancy = { "structure" },
    structural_response = {
        capacity = 35,
        impact = 1,
        absorb = 0,
        thresholds = {
            {
                id = "destroyed",
                remaining = 0,
                becomes = {
                    despawn = true,
                    drops = { { prototype = "metal", quantity = 5 } },
                },
            },
        },
    },
    -- Open 5-sheet steel cabinet skeleton (~3 mm smeared steel, 7870 kg/m3).
    shielding = { { material = "steel", kg_per_m2 = 25 } },
    states = { "empty", "wired", "boarded" },
    build = {
        sound = "smash",
        on = { "component:station_base" },
        with = { metal = 5 },
        secs = 8.0,
        start = "You start assembling a machine frame.",
        done = "The frame is boxed up.",
    },
    seats = { board = {}, components = { layout = "list", cap = 99 } },
    board = { seat = "board" },
    assembly = { seat = "components" },
    transitions = assembly.board_frame({
        metal = 5,
        cut_start = "You start cutting the frame apart.",
        cut_done = "The frame comes apart.",
        closed = "The machine hums to life.",
    }),
}
