-- Full-tile amber lead-silicate glass pane set over a bolted grille.
-- Sits on `glazing` above `cover` and smooths across `fulltile_windows`.
local window_ladders = require("@lib/construction/window_ladders")

return {
    id = "lead_window_pane",
    entity_class = "installed",
    visual_layer = "glazing",
    name_label = "lunatic/tfs:entity.lead_window_pane.name",
    name = "lead glass window pane",
    sprite = "lead_window-0",
    turf = "component:lead_window_pane",
    smooth = {
        group = "fulltile_windows",
        sprites = "lead_window",
    },
    examine = {
        flavor = "A full-tile pane of thick amber lead-silicate glass that attenuates ionizing radiation.",
    },
    transitions = window_ladders.plain_pane_transitions(
        "lead_window_pane_unsealed",
        "You start unfastening the lead glass from its frame.",
        "The lead glass comes loose in its frame."
    ),
}
