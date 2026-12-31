-- Textured floor layout (first-party art/turf/textured_floor.aseprite,
-- matching tg /turf/open/floor/iron/textured_corner_sw).
return {
    id = "textured_floor_corner_sw",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.textured_floor_corner_sw.name",
    name = "southwest corner textured floor",
    sprite = "textured_floor_corner_sw",
    turf = "component:textured_floor_corner_sw",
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
        flavor = "Dimpled deck tiling wrapping a southwest inner tile.",
    },
}
