-- Blue carpet overlay smoothing with matching carpet tiles.
return {
    id = "carpet_blue",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.carpet_blue.name",
    name = "blue carpet",
    sprite = "carpet_blue-0",
    turf = "component:carpet_blue",
    smooth = {
        group = "carpet_blue",
        sprites = "carpet_blue",
    },
}
