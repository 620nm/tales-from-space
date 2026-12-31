-- Smooth tiled floor layout (art/turf/floor_tile.aseprite, matching tg
-- /turf/open/floor/iron/corner dir=2).
return {
    id = "floor_tiles_corner_ne",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.floor_tiles_corner_ne.name",
    name = "northeast corner floor tile",
    sprite = "floor_tiles_corner_ne",
    turf = "component:floor_tiles_corner_ne",
    transitions = {
        {
            sound = "crowbar",
            tool = "crowbar",
            into = "remove_component",
            yields = { floor_tile = 1 },
            done = "You pry up the floor tile.",
        },
    },
    examine = {
        flavor = "Smooth deck tiling with a northeast corner cutout, laid over the station plating.",
    },
}
