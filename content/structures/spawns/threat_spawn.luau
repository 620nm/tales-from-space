-- An invisible, map-authored candidate for a later threat encounter. The
-- marker is retained; gameplay handlers decide when and what to spawn there.
return {
    id = "threat_spawn",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.threat_spawn.name",
    name = "Threat Spawn",
    sprite = "marker_threat_spawn",
    invisible = true,
    dense = false,
    occupancy = {},
    category = "map markers",
    placement = {
        weight = {
            var = "lunatic/tfs:marker_weight",
            kind = "number",
            default = 1,
            min = 0,
            max = 1000000,
            step = 1,
            label = "lunatic/tfs:editor.threat_spawn.weight",
        },
    },
    script = "threat_spawn",
}
