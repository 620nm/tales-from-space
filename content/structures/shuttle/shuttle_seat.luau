-- The shuttle seat with its overhead restraint, tg
-- code/game/objects/structures/beds_chairs/chair.dm:228-243. Drag somebody
-- onto it to buckle them in, click it to let them out (lib/seats.luau).
local drag_rows = require("@lib/drag_rows")
local seats = require("@lib/seats")

local FACES = {
    south = "shuttle_seat_s",
    north = "shuttle_seat_n",
    east = "shuttle_seat_e",
    west = "shuttle_seat_w",
}

return {
    id = "shuttle_seat",
    name = "passenger jump seat",
    name_label = "lunatic/tfs:entity.shuttle_seat.name",
    entity_class = "installed",
    visual_layer = "fixture",
    occupancy = {},
    sprite = "shuttle_seat_s",
    script = "shuttle_seat",
    states = { seats.EMPTY, seats.OCCUPIED },
    facings = { "south", "north", "east", "west" },
    facing_sprites = { [seats.EMPTY] = FACES, [seats.OCCUPIED] = FACES },
    appearance = { layers = seats.layers() },
    actions = {
        {
            id = "unbuckle",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.unbuckle",
            held = { fact = "held.present", value = "false" },
            target = { fact = "target.state", value = seats.OCCUPIED },
        },
        drag_rows.body("buckle", "lunatic/tfs:ui.affordance.buckle_in", seats.EMPTY),
    },
}
