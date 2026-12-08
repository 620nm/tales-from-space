local physical_profiles = require("@lib/physical_profiles")
local writing = require("@lib/writing")

-- One green crayon stick. Thirty successful commits consume its uses.
-- tg crayons.dm:636-690.
local content = {
    id = "crayon_green",
    category = "stationery/writing",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.crayon_green.name",
    name = "green crayon",
    sprite = "crayon_green",
    acts_on_items = true,
    uses = 30,
    writer = {
        font_family = "kalam-bold",
        weight = 700,
        colors = { { name = "green", color = "#A8E61D" } },
    },
}

content.actions = {
    {
        id = "write",
        gesture = "primary",
        route = "held",
        label = "lunatic/tfs:action.crayon.write",
        target = { fact = "target.proto", value = "paper" },
    },
}

if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:crayon_green", { prototype = content.id })
    writing.attach(behavior, content)
end

return content
