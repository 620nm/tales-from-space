-- Smooth tiled floor layout (art/turf/floor_tile.aseprite, matching tg
-- /turf/open/floor/iron/half dir=0/2).
return {
    id = "floor_tiles_half_h",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.floor_tiles_half_h.name",
    name = "horizontal half floor tile",
    sprite = "floor_tiles_half_h",
    turf = "component:floor_tiles_half_h",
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
        flavor = "Horizontally split smooth deck tiling, laid over the station plating.",
    },
}
