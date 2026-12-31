-- Textured floor layout (first-party art/turf/textured_floor.aseprite,
-- matching tg /turf/open/floor/iron/textured_edge_e).
return {
    id = "textured_floor_edge_e",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.textured_floor_edge_e.name",
    name = "east edge textured floor",
    sprite = "textured_floor_edge_e",
    turf = "component:textured_floor_edge_e",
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
        flavor = "Dimpled deck tiling with a wide east border panel.",
    },
}
