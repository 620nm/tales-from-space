-- Textured floor layout (first-party art/turf/textured_floor.aseprite,
-- matching tg /turf/open/floor/iron/textured_half_h).
return {
    id = "textured_floor_half_h",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.textured_floor_half_h.name",
    name = "horizontal half textured floor",
    sprite = "textured_floor_half_h",
    turf = "component:textured_floor_half_h",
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
        flavor = "Dimpled deck tiling split horizontally across the tile.",
    },
}
