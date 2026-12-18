-- Full-tile clear glass pane set over a bolted grille (tg's window.dm).
-- Sits on `glazing` above `cover` and smooths with every full-tile window pane.
local window_ladders = require("@lib/construction/window_ladders")

return {
    id = "window_pane",
    entity_class = "installed",
    visual_layer = "glazing",
    name_label = "lunatic/tfs:entity.window_pane.name",
    name = "window pane",
    sprite = "window-0",
    turf = "component:window_pane",
    smooth = {
        group = "fulltile_windows",
        sprites = "window",
    },
    examine = {
        flavor = "A full-tile glass pane fitted into a metal grille.",
    },
    transitions = window_ladders.plain_pane_transitions(
        "window_pane_unsealed",
        "You start unscrewing the pane from its frame.",
        "The pane sits loose in the frame."
    ),
}
