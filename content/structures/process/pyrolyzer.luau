local assembly = require("@lib/assembly")
local ui_label = require("@lib/ui_label")

-- The pyrolyzer (methane cracker): a stepped twin-block thermal retort and
-- condenser column with a right half-height beaker bay and lower ash hatch,
-- wired as a frame-built structure across its six baked states (assets/sprites/
-- 95-process-machines.ron:19-24).
return {
    id = "pyrolyzer",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.pyrolyzer.name",
    name = "pyrolyzer",
    sprite = "pyrolyzer",
    dense = true,
    occupancy = { "machine" },
    examine = {
        flavor = "A domed thermal retort drum with a top riser and a lower carbon drawer.",
    },
    states = { "standby", "off", "working", "open_empty", "open_beaker", "open" },
    palette_states = { "standby", "off", "working", "open_empty", "open_beaker", "open" },
    state_sprites = {
        standby = "pyrolyzer",
        off = "pyrolyzer_off",
        working = "pyrolyzer_on",
        open_empty = "pyrolyzer_open_empty",
        open_beaker = "pyrolyzer_open_beaker",
        open = "pyrolyzer_open",
    },
    transitions = {
        {
            sound = "smash",
            at = "standby",
            tool = "screwdriver",
            to = "open",
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") },
            done = "lunatic/tfs:structures.pyrolyzer.panel_opened",
        },
        {
            sound = "smash",
            at = "open",
            tool = "screwdriver",
            to = "standby",
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.close_panel") },
            done = "lunatic/tfs:structures.pyrolyzer.panel_closed",
        },
        {
            sound = "crowbar",
            at = "open",
            tool = "crowbar",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.deconstruct")),
            secs = 4.0,
            gone = true,
            leaves = "machine_frame",
            yields = {
                ["machine_board.pyrolyzer"] = 1,
                cable_coil = 6,
                glass = 1,
            },
            start = "lunatic/tfs:structures.pyrolyzer.pry_start",
            done = "lunatic/tfs:structures.pyrolyzer.pry_done",
        },
    },
}
