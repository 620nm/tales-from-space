-- The pipe dispenser (`/obj/machinery/pipedispenser`,
-- code/game/machinery/pipe/pipe_dispenser.dm). Its shelf catalog, 1s cooldown,
-- and infinite-stock flag live in `content/lib/vending_shelves.luau` and run
-- through `content/fixtures/pipe_dispenser.luau`.
local content = {
    id = "pipe_dispenser",
    category = "atmos/machinery",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.pipe_dispenser.name",
    name = "pipe dispenser",
    sprite = "pipe_dispenser",
    sounds = { dispense = "vend" },
    occupancy = { "machine" },
    script = "pipe_dispenser",
    corded = true,
}

-- The fittings it takes back are the ones it stocks (`vending_shelves.stocks`),
-- and every one of them carries the `pipe_part` tag.
content.actions = {
    {
        id = "browse",
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance.browse_shelf",
    },
    {
        id = "return_fitting",
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance.return_fitting",
        held = { fact = "held.tag", value = "pipe_part" },
        uses_held = true,
    },
}

return content
