-- Dark station tiling (tg /turf/open/floor/iron/dark, iron_floor.dm:119-122).
return {
    id = "dark_floor",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.dark_floor.name",
    name = "dark floor",
    sprite = "dark_floor",
    turf = "component:dark_floor",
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
        flavor = "Dark station tiling, laid over the deck plating.",
    },
}
