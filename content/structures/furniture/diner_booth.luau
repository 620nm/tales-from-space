-- A cushioned booth bench that joins adjacent same-facing bench tiles linearly.
local seats = require("@lib/seats")

local function facing_set(prefix: string): { south: string, north: string, east: string, west: string }
    return {
        south = prefix .. "_s",
        north = prefix .. "_n",
        east = prefix .. "_e",
        west = prefix .. "_w",
    }
end

return {
    id = "diner_booth",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.diner_booth.name",
    name = "diner booth",
    sprite = "diner_booth_solo_s",
    script = "diner_booth",
    occupancy = {},
    states = { "solo", "join_right", "join_left", "join_both" },
    linear_join = {
        solo = "solo",
        right = "join_right",
        left = "join_left",
        both = "join_both",
    },
    facings = { "south", "north", "east", "west" },
    facing_sprites = {
        solo = facing_set("diner_booth_solo"),
        join_right = facing_set("diner_booth_join_right"),
        join_left = facing_set("diner_booth_join_left"),
        join_both = facing_set("diner_booth_join_both"),
    },
    hint_flags = { seats.OCCUPIED_FLAG },
    actions = seats.plain_actions(),
}
