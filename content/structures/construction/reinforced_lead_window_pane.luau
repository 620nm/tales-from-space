-- Full-tile rod-reinforced amber lead-silicate glass pane set over a bolted grille.
-- Sits on `glazing` above `cover`; a lit welder opens rung 1 of the five-tool ladder.
local window_ladders = require("@lib/construction/window_ladders")

return {
    id = "reinforced_lead_window_pane",
    entity_class = "installed",
    visual_layer = "glazing",
    name_label = "lunatic/tfs:entity.reinforced_lead_window_pane.name",
    name = "reinforced lead glass window pane",
    sprite = "rlead_window-0",
    turf = "component:reinforced_lead_window_pane",
    smooth = {
        group = "fulltile_windows",
        sprites = "rlead_window",
    },
    examine = {
        flavor = "A full-tile pane of rod-reinforced amber lead-silicate glass for high-integrity radiation shielding.",
    },
    transitions = window_ladders.reinforced_pane_transitions("reinforced_lead_window_frame"),
}
