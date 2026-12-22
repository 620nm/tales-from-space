-- tg's titanium shuttle wall uses shuttle_wall.dmi and shares its icon with
-- the /interior subtype (mineral_walls.dm:266-281,299-305).
return {
    id = "titanium_wall",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.titanium_wall.name",
    name = "titanium wall",
    sprite = "titanium_wall-0",
    turf = "component:titanium_wall",
    smooth = {
        group = "titanium_walls",
        sprites = "titanium_wall",
    },
}
