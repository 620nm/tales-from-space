-- Unsealed amber lead-silicate window pane sitting over a retained `grille`
-- component. Keeps `glass` occupancy (airtight) until pried out with a crowbar;
-- screwdriver restores the `lead_window_pane` turf component.
local window_ladders = require("@lib/construction/window_ladders")

return {
    id = "lead_window_pane_unsealed",
    entity_class = "installed",
    visual_layer = "glazing",
    name_label = "lunatic/tfs:entity.lead_window_pane_unsealed.name",
    name = "unsealed lead glass window pane",
    sprite = "lead_window-0",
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
    -- Matches `lead_window_pane` (40 mm high-lead shielding glass, 5100 kg/m3) while seated in grille.
    shielding = { { material = "lead_glass", kg_per_m2 = 204 } },
    states = window_ladders.PLAIN_STATES,
    examine = {
        flavor = "A lead-silicate window pane loosened from its frame, ready to be pried out or fastened back down.",
    },
    transitions = window_ladders.plain_unsealed_transitions({
        component = "lead_window_pane",
        yields_item = "lead_glass",
        reseal_start = "You start fastening the lead glass to its frame.",
        reseal_done = "The lead glass is fastened to its frame.",
        pry_start = "You start prying the lead glass out of the grille.",
        pry_done = "The lead glass pops free of the grille.",
    }),
}
