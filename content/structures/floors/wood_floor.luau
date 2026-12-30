-- Wooden plank floor with automatic thin trim along boundaries with other floors.
return {
    id = "wood_floor",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.wood_floor.name",
    name = "wooden floor",
    sprite = "wood_floor-0",
    turf = "component:wood_floor",
    smooth = {
        group = "wood_floor",
        flow = { "wall", "titanium_wall", "reinforced_wall", "lead_wall", "rock" },
        sprites = "wood_floor",
    },
    examine = {
        flavor = "Warm varnished plank flooring trimmed along open deck edges.",
    },
}
