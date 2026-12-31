-- Textured floor tiling (first-party two-layer art/turf/textured_floor.aseprite,
-- matching tg /turf/open/floor/iron/textured, iron_floor.dm:76-80).
return {
    id = "textured_floor",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.textured_floor.name",
    name = "textured floor",
    sprite = "textured_floor",
    turf = "component:textured_floor",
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
        flavor = "Dimpled deck tiling, laid over the station plating.",
    },
}
