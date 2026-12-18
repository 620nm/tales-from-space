local physical_profiles = require("@lib/physical_profiles")
local pipe_layer_cycle = require("@lib/pipe_layer_cycle")
-- A junction, in your hands.
--
-- tg draws every `/obj/item/pipe` from its machine's own `pipe_state`
-- in `pipe_item.dmi` (construction.dm:17,216) -- `"junction"` here
-- (heat_exchange/junction.dm:16).
local content = {
    id = "radiator_junction_fitting",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.radiator_junction_fitting.name",
    name = "junction fitting",
    hint_tags = { "pipe_part" },
    sprite = "radiator_junction_loose",
    category = "fittings",
    inhand_sprite = { "held_pipe_l", "held_pipe_r" },
    -- The main this one will stand on, 1..=5: the engine's dial, set by
    -- the dispenser before it hands the part over (tg's
    -- `set_piping_layer` off the RPD, RPD.dm:569). Starts on the
    -- distribution run, PIPING_LAYER_DEFAULT.
    modes = 5,
    mode = 2,
    -- Alt+click turns it: tg gives every pipe item `simple_rotation`
    -- (code/game/machinery/pipe/construction.dm:169).
    gestures = pipe_layer_cycle.FITTING_GESTURES,
    actions = pipe_layer_cycle.fitting_rows(),
}

if sim ~= nil then
    pipe_layer_cycle.attach_fitting(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    )
end

return content
