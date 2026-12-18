-- Full-tile rod-reinforced glass pane set over a bolted grille (tg's window.dm).
-- Sits on `glazing` above `cover`; a lit welder opens rung 1 of the five-tool ladder.
local window_ladders = require("@lib/construction/window_ladders")

return {
    id = "reinforced_window_pane",
    entity_class = "installed",
    visual_layer = "glazing",
    name_label = "lunatic/tfs:entity.reinforced_window_pane.name",
    name = "reinforced window pane",
    sprite = "rwindow-0",
    turf = "component:reinforced_window_pane",
    smooth = {
        group = "fulltile_windows",
        sprites = "rwindow",
    },
    examine = {
        flavor = "A full-tile rod-reinforced glass pane bolted into a metal grille.",
    },
    transitions = window_ladders.reinforced_pane_transitions("reinforced_window_frame"),
}
