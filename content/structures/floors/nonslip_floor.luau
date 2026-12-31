-- Nonslip floor tiling (tg /turf/open/floor/noslip, misc_floor.dm:139-151).
return {
    id = "nonslip_floor",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.nonslip_floor.name",
    name = "nonslip floor",
    sprite = "nonslip_floor",
    turf = "component:nonslip_floor",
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
        flavor = "High-traction nonslip tiling, laid over the deck plating.",
    },
}
