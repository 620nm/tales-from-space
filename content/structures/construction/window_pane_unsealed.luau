-- Unsealed plain glass window pane sitting over a retained `grille` component.
-- Keeps `glass` occupancy (airtight) until pried out with a crowbar; screwdriver
-- restores the `window_pane` turf component.
local window_ladders = require("@lib/construction/window_ladders")

return {
    id = "window_pane_unsealed",
    entity_class = "installed",
    visual_layer = "glazing",
    name_label = "lunatic/tfs:entity.window_pane_unsealed.name",
    name = "unsealed window pane",
    sprite = "window-0",
    occupancy = { "glass" },
    structural_response = {
        capacity = 10,
        impact = 1,
        absorb = 6,
        thresholds = {
            {
                id = "shattered",
                remaining = 0,
                becomes = {
                    despawn = true,
                    drops = { { prototype = "shard", quantity = 2 } },
                },
            },
        },
    },
    -- Matches `window_pane` (20 mm soda-lime glass, 2500 kg/m3) while seated in grille.
    shielding = { { material = "glass", kg_per_m2 = 50 } },
    states = window_ladders.PLAIN_STATES,
    examine = {
        flavor = "A glass window pane loosened from its frame, ready to be pried out or fastened back down.",
    },
    transitions = window_ladders.plain_unsealed_transitions({
        component = "window_pane",
        yields_item = "glass",
        reseal_start = "You start screwing the pane back down.",
        reseal_done = "The pane is secure again.",
        pry_start = "You start levering the pane out of the frame.",
        pry_done = "The pane comes free.",
    }),
}
