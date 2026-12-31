-- Closed smooth iron catwalk floor over station plating (tg catwalk_plating.dm:28-31,91-95).
return {
    id = "catwalk_floor_smooth_iron",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.catwalk_floor_smooth_iron.name",
    name = "smooth iron catwalk floor",
    sprite = "catwalk_floor_smooth_iron",
    turf = "component:catwalk_floor_smooth_iron",
    examine = {
        flavor = "Flooring that shows its contents underneath. You can unscrew it to reveal the contents beneath.",
    },
}
