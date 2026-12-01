local physical_profiles = require("@lib/physical_profiles")
-- The box is native storage stocked with one thirty-use stick of each
-- color. The sticks are ordinary items, so taking and returning them uses
-- the same capacity and custody rules as every other container.
-- tg crayons.dm:24-74, :628-634, :726-752.
local content = {
    id = "crayon_box",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.crayon_box.name",
    name = "box of crayons",
    sprite = "crayon_box",
    storage = { seat = "storage" },
    seats = { storage = { layout = "list", cap = 7 } },
    show_contents = true,
    holds = {
        "crayon_red",
        "crayon_orange",
        "crayon_yellow",
        "crayon_green",
        "crayon_blue",
        "crayon_purple",
        "crayon_black",
    },
}

return content
