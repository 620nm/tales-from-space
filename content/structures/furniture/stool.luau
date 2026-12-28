-- A four-legged cushioned stool with upright and knocked states.
local seats = require("@lib/seats")

return {
    id = "stool",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.stool.name",
    name = "stool",
    sprite = "stool_s",
    script = "stool",
    occupancy = {},
    states = { "upright", "knocked" },
    facings = { "south", "north", "east", "west" },
    facing_sprites = {
        upright = { south = "stool_s", north = "stool_n", east = "stool_e", west = "stool_w" },
        knocked = {
            south = "stool_knocked_s",
            north = "stool_knocked_n",
            east = "stool_knocked_e",
            west = "stool_knocked_w",
        },
    },
    hint_flags = { seats.OCCUPIED_FLAG },
    actions = seats.plain_actions(),
}
