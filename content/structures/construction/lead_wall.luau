-- Lead-lined steel radiation bulkhead (`component:lead_wall`, 5 cm Pb + 5 mm steel).
local welding = require("@lib/welding")

return {
    id = "lead_wall",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.lead_wall.name",
    name = "lead wall",
    sprite = "lead_wall-0",
    turf = "component:lead_wall",
    examine = {
        flavor = "A steel-clad bulkhead lined with 5 cm of solid lead "
            .. "(567 kg/m2 Pb, 40 kg/m2 steel). It cuts hard gamma radiation "
            .. "to under two percent.",
    },
    smooth = {
        group = "walls",
        with = { "walls", "titanium_walls" },
        sprites = "lead_wall",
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
            yields = { lead_sheet = 2 },
            start = "You start slicing the lead-lined wall apart.",
            done = "The lead-lined wall comes apart.",
        },
    },
}
