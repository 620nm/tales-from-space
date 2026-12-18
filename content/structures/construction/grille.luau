-- Bolted metal grille component over `station_base` (tg's grille.dm).
-- Dense to bodies and projectiles while passing sight and air. Two rods weave
-- one in place; cutters snip it back to two rods; screwdriver unfastens it into
-- a loose `grille_unbolted` structure; two sheets of glass fit a pane onto the
-- `glazing` layer directly above it.
local ui_label = require("@lib/ui_label")

return {
    id = "grille",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.grille.name",
    name = "grille",
    sprite = "grille",
    turf = "component:grille",
    examine = {
        flavor = "A flimsy framework of metal rods bolted to the deck.",
    },
    build = {
        sound = "smash",
        on = { "component:station_base" },
        with = { rod = 2 },
        secs = 1.0,
        start = "You start weaving the rods into a grille.",
        done = "The grille stands.",
    },
    transitions = {
        {
            sound = "smash",
            tool = "cutters",
            secs = 1.0,
            yields = { rod = 2 },
            into = "remove_component",
            start = "You start snipping the grille apart.",
            done = "The grille comes apart.",
        },
        -- tg gates glazing on a fastened grille (grille.dm); screwdriver toggles with no delay.
        {
            sound = "smash",
            tool = "screwdriver",
            into = "remove_component",
            leaves = "grille_unbolted",
            done = "You unfasten the grille from the floor.",
        },
        {
            sound = "smash",
            with = { glass = 2 },
            secs = 2.0,
            into = "add_component:window_pane",
            start = "You start fitting the pane into the grille.",
            done = "The window settles into its frame.",
        },
        {
            sound = "smash",
            with = { rglass = 2 },
            secs = 2.0,
            hint = {
                id = "rebuild_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.rebuild_reinforced_glass"),
                suggest = true,
            },
            into = "add_component:reinforced_window_pane",
            start = "You start fitting the reinforced pane.",
            done = "The reinforced window settles into its frame.",
        },
        {
            sound = "smash",
            with = { lead_glass = 2 },
            secs = 2.0,
            into = "add_component:lead_window_pane",
            start = "You start fitting the lead glass to the grille.",
            done = "The lead glass settles into the grille.",
        },
        {
            sound = "smash",
            with = { reinforced_lead_glass = 2 },
            secs = 2.0,
            hint = {
                id = "fit_reinforced_lead_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.fit_reinforced_lead_glass"),
                suggest = true,
            },
            into = "add_component:reinforced_lead_window_pane",
            start = "You start bolting the reinforced lead glass to the grille.",
            done = "The reinforced lead glass bolts into the grille.",
        },
    },
}
