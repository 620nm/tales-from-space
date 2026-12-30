-- tg's titanium shuttle wall uses shuttle_wall.dmi and shares its icon with
-- the /interior subtype (mineral_walls.dm:266-281,299-305). It comes apart as any
-- wall does: ten seconds, a girder and two sheets of its own (walls.dm:26,36-38,113).
local welding = require("@lib/welding")

return {
    id = "titanium_wall",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.titanium_wall.name",
    name = "titanium wall",
    sprite = "titanium_wall-0",
    turf = "component:titanium_wall",
    examine = {
        flavor = "A 3 cm titanium alloy hull wall over a steel girder "
            .. "(155 kg/m2). Lighter than steel plating, passing roughly "
            .. "two-fifths of hard gamma rays.",
    },
    smooth = {
        group = "titanium_walls",
        sprites = "titanium_wall",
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
            yields = { titanium = 2 },
            start = "You start slicing the hull apart.",
            done = "The hull plating comes off.",
        },
    },
}
