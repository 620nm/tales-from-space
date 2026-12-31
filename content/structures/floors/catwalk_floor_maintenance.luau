-- Closed maintenance catwalk floor over station plating (tg catwalk_plating.dm:8-31).
return {
    id = "catwalk_floor_maintenance",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.catwalk_floor_maintenance.name",
    name = "maintenance catwalk floor",
    sprite = "catwalk_floor_maint",
    turf = "component:catwalk_floor_maintenance",
    examine = {
        flavor = "Flooring that shows its contents underneath. You can unscrew it to reveal the contents beneath.",
    },
}
