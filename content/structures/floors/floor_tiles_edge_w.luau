-- Smooth tiled floor layout (art/turf/floor_tile.aseprite, matching tg
-- /turf/open/floor/iron/edge dir=3).
return {
    id = "floor_tiles_edge_w",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.floor_tiles_edge_w.name",
    name = "west edge floor tile",
    sprite = "floor_tiles_edge_w",
    turf = "component:floor_tiles_edge_w",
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
        flavor = "Smooth deck tiling with a west edge strip, laid over the station plating.",
    },
}
