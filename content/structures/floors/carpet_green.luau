-- Green carpet overlay smoothing with matching carpet tiles.
return {
    id = "carpet_green",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.carpet_green.name",
    name = "green carpet",
    sprite = "carpet_green-0",
    turf = "component:carpet_green",
    smooth = {
        group = "carpet_green",
        sprites = "carpet_green",
    },
}
