-- Purple carpet overlay smoothing with matching carpet tiles.
return {
    id = "carpet_purple",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.carpet_purple.name",
    name = "purple carpet",
    sprite = "carpet_purple-0",
    turf = "component:carpet_purple",
    smooth = {
        group = "carpet_purple",
        sprites = "carpet_purple",
    },
}
