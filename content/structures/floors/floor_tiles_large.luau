-- Smooth tiled floor layout (art/turf/floor_tile.aseprite, matching tg
-- /turf/open/floor/iron/large).
return {
    id = "floor_tiles_large",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.floor_tiles_large.name",
    name = "large floor tile",
    sprite = "floor_tiles_large",
    turf = "component:floor_tiles_large",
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
        flavor = "Large smooth deck tiling, laid over the station plating.",
    },
}
