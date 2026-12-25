-- An invisible, map-authored candidate for a crew body. Its location is
-- retained in the live world so the mode's round.spawn policy can choose it.
local roles = require("@lib/crew/roles")

return {
    id = "player_spawn",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.player_spawn.name",
    name = "Player Spawn",
    sprite = "marker_player_spawn",
    invisible = true,
    occupancy = {},
    category = "map markers",
    placement = {
        weight = {
            field = "lunatic/tfs:marker_weight",
            kind = "number",
            default = 1,
            min = 0,
            max = 1000000,
            step = 1,
            label = "lunatic/tfs:editor.player_spawn.weight",
        },
        jobs = {
            field = "lunatic/tfs:marker_jobs",
            kind = "words",
            default = "",
            label = "lunatic/tfs:editor.player_spawn.jobs",
            options = roles.job_filter_options,
        },
        roles = {
            field = "lunatic/tfs:marker_roles",
            kind = "words",
            default = "",
            label = "lunatic/tfs:editor.player_spawn.roles",
            options = { "antagonist", "builder", "crew" },
        },
        fallback = {
            field = "lunatic/tfs:marker_fallback",
            kind = "flag",
            default = false,
            label = "lunatic/tfs:editor.player_spawn.fallback",
        },
        arrivals = {
            field = "lunatic/tfs:marker_arrivals",
            kind = "flag",
            default = false,
            label = "lunatic/tfs:editor.player_spawn.arrivals",
        },
    },
    script = "player_spawn",
}
