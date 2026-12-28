-- Red carpet overlay smoothing with matching carpet tiles.
return {
    id = "carpet_red",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.carpet_red.name",
    name = "red carpet",
    sprite = "carpet_red-0",
    turf = "component:carpet_red",
    smooth = {
        group = "carpet_red",
        sprites = "carpet_red",
    },
}
