-- A swivel pedestal bar stool with upright and knocked states.
local seats = require("@lib/seats")

return {
    id = "bar_stool",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.bar_stool.name",
    name = "bar stool",
    sprite = "bar_stool_s",
    script = "bar_stool",
    occupancy = {},
    states = { "upright", "knocked" },
    facings = { "south", "north", "east", "west" },
    facing_sprites = {
        upright = {
            south = "bar_stool_s",
            north = "bar_stool_n",
            east = "bar_stool_e",
            west = "bar_stool_w",
        },
        knocked = {
            south = "bar_stool_knocked_s",
            north = "bar_stool_knocked_n",
            east = "bar_stool_knocked_e",
            west = "bar_stool_knocked_w",
        },
    },
    hint_flags = { seats.OCCUPIED_FLAG },
    actions = seats.plain_actions(),
}
