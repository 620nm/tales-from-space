-- A bolted grille set with rod-reinforced amber lead-silicate glass.
-- Uses tg's five-tool disassembly and four-tool repair ladder (`grille.luau`,
-- `window.dm`'s `*_act_secondary` chain); unbolting the cut frame returns the
-- two reinforced lead glass sheets and leaves a bolted `grille` standing.
local ui_label = require("@lib/ui_label")
local welding = require("@lib/welding")

return {
    id = "reinforced_lead_glass_grille",
    entity_class = "installed",
    visual_layer = "large_object",
    name_label = "lunatic/tfs:entity.reinforced_lead_glass_grille.name",
    name = "reinforced lead glass grille",
    sprite = "grille",
    occupancy = { "grille", "glass" },
    motion_response = {
        mass = 50.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.45,
        public_contacts = true,
    },
    states = {
        "reinforced",
        "heated",
        "unscrewed",
        "popped",
        "cut",
    },
    palette_states = { "reinforced" },
    state_sprites = {
        reinforced = { "grille", "rlead_window-0" },
        heated = { "grille", "rlead_window-0" },
        unscrewed = { "grille", "rlead_window-0" },
        popped = { "grille", "rlead_window-0" },
        cut = { "grille", "rlead_window-0" },
    },
    -- The pane joins its neighbours as tg's fulltile windows do
    -- (code/game/objects/structures/window.dm:752-754); the grille under
    -- it stays whole, so the junction picture replaces the stack's pane.
    smooth = {
        group = "fulltile_windows",
        sprites = "rlead_window",
        layer = 2,
    },
    examine = {
        flavor = "A bolted grille set with rod-reinforced amber lead-silicate glass for high-integrity radiation shielding.",
    },
    transitions = {
        {
            sound = "smash",
            at = "reinforced",
            tool = "welder",
            secs = 15.0,
            fuel = 0.45,
            hint = {
                requirement = welding.LIT,
                id = "heat_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.heat_reinforced_glass"),
            },
            to = "heated",
            start = "You start heating the security screws.",
            done = "The security screws glow white hot.",
        },
        {
            sound = "smash",
            at = "heated",
            tool = "screwdriver",
            secs = 5.0,
            hint = {
                id = "remove_reinforced_glass_screws",
                label = ui_label.pack("lunatic/tfs:ui.affordance.remove_reinforced_glass_screws"),
            },
            to = "unscrewed",
            start = "You dig into the heated screws.",
            done = "The screws come out, and a gap opens around the pane.",
        },
        {
            sound = "smash",
            at = "unscrewed",
            tool = "crowbar",
            secs = 4.0,
            hint = {
                id = "pry_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.pry_reinforced_glass"),
            },
            to = "popped",
            start = "You wedge the crowbar into the gap and pry.",
            done = "The panel pops out, exposing thin metal bars.",
        },
        {
            sound = "smash",
            at = "popped",
            tool = "cutters",
            secs = 2.0,
            hint = {
                id = "cut_reinforced_glass_bars",
                label = ui_label.pack("lunatic/tfs:ui.affordance.cut_reinforced_glass_bars"),
            },
            to = "cut",
            start = "You start cutting the exposed bars.",
            done = "The panel falls away, exposing the frame bolts.",
        },
        {
            sound = "smash",
            at = "cut",
            tool = "wrench",
            secs = 4.0,
            hint = {
                id = "unbolt_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.unbolt_reinforced_glass"),
            },
            yields = { reinforced_lead_glass = 2 },
            gone = true,
            leaves = "grille",
            start = "You start unfastening the frame bolts.",
            done = "The bolts back out and the pane comes loose.",
        },

        -- Reversible intermediate rungs matching `grille.luau`.
        {
            sound = "smash",
            at = "heated",
            tool = "welder",
            secs = 15.0,
            fuel = 0.45,
            hint = {
                requirement = welding.LIT,
                id = "repair_reinforced_lead_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.repair_reinforced_lead_glass"),
            },
            to = "reinforced",
            start = "You start securing the heated security screws.",
            done = "The reinforced lead window is secure again.",
        },
        {
            sound = "smash",
            at = "unscrewed",
            tool = "screwdriver",
            secs = 5.0,
            hint = {
                id = "replace_reinforced_glass_screws",
                label = ui_label.pack("lunatic/tfs:ui.affordance.replace_reinforced_glass_screws"),
            },
            to = "heated",
            start = "You start replacing the security screws.",
            done = "The screws hold the pane in place again.",
        },
        {
            sound = "smash",
            at = "popped",
            tool = "crowbar",
            secs = 4.0,
            hint = {
                id = "reseat_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.reseat_reinforced_glass"),
            },
            to = "unscrewed",
            start = "You start levering the panel back into the frame.",
            done = "The panel sits in the frame again.",
        },
        {
            sound = "smash",
            at = "cut",
            tool = "welder",
            secs = 2.0,
            fuel = 0.3,
            hint = {
                requirement = welding.LIT,
                id = "weld_reinforced_glass_bars",
                label = ui_label.pack("lunatic/tfs:ui.affordance.weld_reinforced_glass_bars"),
            },
            to = "popped",
            start = "You start welding the security bars back together.",
            done = "The security bars hold the panel again.",
        },
    },
}
