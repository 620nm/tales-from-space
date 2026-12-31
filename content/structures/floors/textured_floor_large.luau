-- Textured floor layout (first-party art/turf/textured_floor.aseprite,
-- matching tg /turf/open/floor/iron/textured_large).
return {
    id = "textured_floor_large",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.textured_floor_large.name",
    name = "large textured floor",
    sprite = "textured_floor_large",
    turf = "component:textured_floor_large",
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
        flavor = "Large dimpled deck tiling, laid over the station plating.",
    },
}
