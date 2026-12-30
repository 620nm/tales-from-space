-- A wall knows what a torch does to it. Ten seconds is tg's
-- slicing_duration (walls.dm), copied deliberately: feel parity is the
-- point, not an improvement.
--
-- A sliced wall is its parts again: plating underfoot, the girder left
-- standing, two sheets loose on the floor. `leaves` is the girder
-- because a girder is a structure, not a stack -- refunding it as
-- material would make it something you carry in a pocket.
local welding = require("@lib/welding")

return {
    id = "wall",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.wall.name",
    name = "wall",
    sprite = "wall-0",
    turf = "component:wall",
    examine = {
        flavor = "A standard 2 cm steel bulkhead (157 kg/m2). It stops alpha "
            .. "and beta radiation, while passing roughly a third of hard "
            .. "gamma rays.",
    },
    -- tg walls.dm:17-19, mineral_walls.dm:278-279: regular and reinforced
    -- walls share a group and join titanium walls one-way.
    smooth = {
        group = "walls",
        with = { "walls", "titanium_walls" },
        sprites = "wall",
    },
    transitions = {
        {
            sound = "smash",
            tool = "welder",
            hint = welding.lit(),
            secs = 10.0,
            fuel = 0.3,
            into = "remove_component",
            leaves = "girder",
            yields = { metal = 2 },
            start = "You start slicing the wall apart.",
            done = "The wall comes apart.",
        },
    },
}
