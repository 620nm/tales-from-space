-- Textured floor layout (first-party art/turf/textured_floor.aseprite,
-- matching tg /turf/open/floor/iron/textured_corner_ne).
return {
    id = "textured_floor_corner_ne",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.textured_floor_corner_ne.name",
    name = "northeast corner textured floor",
    sprite = "textured_floor_corner_ne",
    turf = "component:textured_floor_corner_ne",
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
        flavor = "Dimpled deck tiling wrapping a northeast inner tile.",
    },
}
