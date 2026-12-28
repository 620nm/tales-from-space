-- Cyan carpet overlay smoothing with matching carpet tiles.
return {
    id = "carpet_cyan",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.carpet_cyan.name",
    name = "cyan carpet",
    sprite = "carpet_cyan-0",
    turf = "component:carpet_cyan",
    smooth = {
        group = "carpet_cyan",
        sprites = "carpet_cyan",
    },
}
