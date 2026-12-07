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
    sprite = "wall",
    turf = "component:wall",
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
