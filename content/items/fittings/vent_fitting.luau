local physical_profiles = require("@lib/physical_profiles")
local pipe_layer_cycle = require("@lib/pipe_layer_cycle")
-- An air vent, in your hands.
--
-- tg draws every `/obj/item/pipe` from its machine's own `pipe_state`
-- in `pipe_item.dmi` (construction.dm:17,216) -- `"uvent"` here
-- (components/unary_devices/vent_pump.dm:16), and names the loose form
-- "air vent fitting" (construction.dm:53).
local content = {
    id = "vent_fitting",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.vent_fitting.name",
    name = "air vent fitting",
    hint_tags = { "pipe_part" },
    sprite = "vent_loose",
    category = "fittings",
    inhand_sprite = { "held_pipe_l", "held_pipe_r" },
    -- The main this one will stand on, 1..=5, and it is the ENGINE's
    -- dial rather than this file's: `modes` mints it, the dispenser
    -- sets it before it hands the part over (tg's `set_piping_layer`
    -- off the RPD, RPD.dm:569), and `attach_pipe_device` reads it when
    -- the machine stands up. Every `/obj/item/pipe` in tg carries one.
    -- Starting on the distribution run, tg's PIPING_LAYER_DEFAULT
    -- (__DEFINES/atmospherics/atmos_piping.dm:80).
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
