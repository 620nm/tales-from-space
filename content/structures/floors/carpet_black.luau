-- Black carpet overlay smoothing with matching carpet tiles.
return {
    id = "carpet_black",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.carpet_black.name",
    name = "black carpet",
    sprite = "carpet_black-0",
    turf = "component:carpet_black",
    smooth = {
        group = "carpet_black",
        sprites = "carpet_black",
    },
}
