-- Partially disassembled reinforced lead-glass window pane over a retained
-- `grille` component. Carries rungs 2-5 of tg's five-tool disassembly ladder
-- and its reversible repair steps while keeping `glass` occupancy airtight.
local window_ladders = require("@lib/construction/window_ladders")

return {
    id = "reinforced_lead_window_frame",
    entity_class = "installed",
    visual_layer = "glazing",
    name_label = "lunatic/tfs:entity.reinforced_lead_window_frame.name",
    name = "reinforced lead window frame",
    sprite = "rlead_window-0",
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
    -- Matches `reinforced_lead_window_pane` (40 mm lead glass + steel rods) while seated in grille.
    shielding = {
        { material = "lead_glass", kg_per_m2 = 204 },
        { material = "steel", kg_per_m2 = 30 },
    },
    states = window_ladders.REINFORCED_STATES,
    state_sprites = window_ladders.reinforced_state_sprites("rlead_window-0"),
    examine = {
        flavor = "A rod-reinforced lead-silicate window pane partway through disassembly.",
    },
    transitions = window_ladders.reinforced_frame_transitions({
        component = "reinforced_lead_window_pane",
        yields_item = "reinforced_lead_glass",
        repair_hint_id = "repair_reinforced_lead_glass",
        repair_hint_label = "lunatic/tfs:ui.affordance.repair_reinforced_lead_glass",
        repair_done = "The reinforced lead window is secure again.",
    }),
}
