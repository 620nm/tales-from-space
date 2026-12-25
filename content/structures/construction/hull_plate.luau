-- The reinforced plate of a ship's roof (docs/SHUTTLE-SHIPS.md, Roofs): a
-- `reinforced_floor` that sheds snow. The rods come up with the same wrench.
return {
    id = "hull_plate",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.hull_plate.name",
    name = "reinforced hull plate",
    sprite = "reinforced_floor",
    turf = "component:hull_plate",
    transitions = {
        {
            sound = "smash",
            tool = "wrench",
            secs = 3.0,
            into = "remove_component",
            yields = { rod = 2 },
            start = "You start removing the reinforcement rods.",
            done = "The rods come up, leaving bare plating.",
        },
    },
}
