-- Partially disassembled reinforced window pane over a retained `grille`
-- component. Carries rungs 2-5 of tg's five-tool disassembly ladder and its
-- reversible repair steps while keeping `glass` occupancy airtight throughout.
local window_ladders = require("@lib/construction/window_ladders")

return {
    id = "reinforced_window_frame",
    entity_class = "installed",
    visual_layer = "glazing",
    name_label = "lunatic/tfs:entity.reinforced_window_frame.name",
    name = "reinforced window frame",
    sprite = "rwindow-0",
    occupancy = { "glass" },
    structural_response = {
        capacity = 25,
        impact = 1,
        absorb = 14,
        thresholds = {
            {
                id = "shattered",
                remaining = 0,
                becomes = {
                    despawn = true,
                    drops = {
                        { prototype = "shard", quantity = 2 },
                        { prototype = "rod", quantity = 1 },
                    },
                },
            },
        },
    },
    -- Matches `reinforced_window_pane` (20 mm glass + steel rods) while seated in grille.
    shielding = {
        { material = "glass", kg_per_m2 = 50 },
        { material = "steel", kg_per_m2 = 25 },
    },
    states = window_ladders.REINFORCED_STATES,
    state_sprites = window_ladders.reinforced_state_sprites("rwindow-0"),
    examine = {
        flavor = "A rod-reinforced window pane partway through disassembly.",
    },
    transitions = window_ladders.reinforced_frame_transitions({
        component = "reinforced_window_pane",
        yields_item = "rglass",
        repair_hint_id = "repair_reinforced_glass",
        repair_hint_label = "lunatic/tfs:ui.affordance.repair_reinforced_glass",
        repair_done = "The reinforced window is secure again.",
    }),
}
