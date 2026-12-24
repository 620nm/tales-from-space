-- A mast lamp with its own cell: light for a yard no lighting line reaches.
-- It joins no network, so a deck can dock beside it (docs/SHUTTLES.md).
--
-- tg's `/obj/machinery/power/floodlight` (code/modules/power/floodlight.dm:136-150)
-- draws from a wire node and has three brightness steps. NOT PORTED: the
-- draw, the steps, its frame and its repair.
return {
    id = "floodlight",
    entity_class = "installed",
    visual_layer = "large_object",
    occupancy = { "machine" },
    name_label = "lunatic/tfs:entity.floodlight.name",
    name = "floodlight",
    sprite = "floodlight",
    states = { "idle" },
    light = { range = 10, power = 1.0, color = "#F3FFFA" },
    category = "power",
    examine = { flavor = "A bank of lamps on a pole. The cell in its foot outlasts most shifts." },
}
