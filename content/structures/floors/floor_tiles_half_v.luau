-- Smooth tiled floor layout (art/turf/floor_tile.aseprite, matching tg
-- /turf/open/floor/iron/half dir=1/3).
return {
    id = "floor_tiles_half_v",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.floor_tiles_half_v.name",
    name = "vertical half floor tile",
    sprite = "floor_tiles_half_v",
    turf = "component:floor_tiles_half_v",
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
        flavor = "Vertically split smooth deck tiling, laid over the station plating.",
    },
}
