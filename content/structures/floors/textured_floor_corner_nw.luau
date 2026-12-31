-- Textured floor layout (first-party art/turf/textured_floor.aseprite,
-- matching tg /turf/open/floor/iron/textured_corner_nw).
return {
    id = "textured_floor_corner_nw",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.textured_floor_corner_nw.name",
    name = "northwest corner textured floor",
    sprite = "textured_floor_corner_nw",
    turf = "component:textured_floor_corner_nw",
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
        flavor = "Dimpled deck tiling wrapping a northwest inner tile.",
    },
}
