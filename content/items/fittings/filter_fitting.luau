local physical_profiles = require("@lib/physical_profiles")
local pipe_layer_cycle = require("@lib/pipe_layer_cycle")
-- A filter fitting: the machine before anyone has bolted it down.
--
-- tg's `/obj/item/pipe/trinary/flippable/filter`
-- (code/game/machinery/pipe/construction.dm, the PIPE_TRIN_M family).
-- Every atmospherics device in the game arrives this way and none of
-- them is a special case: you drop the fitting on the run and wrench
-- it, and `/obj/item/pipe/wrench_act` deletes the item and stands the
-- machine up in its place (construction.dm:268-312). Taking one apart
-- runs the trade backwards -- see structures/filter.luau, where the
-- expert on what a wrench does to a filter lives.
--
-- The picture is tg's own `pipe_state` for this machine, "filter" in
-- pipe_item.dmi (construction.dm:212): the device drawn with no pipe
-- joined to it, which is exactly what one in your hands is.
--
-- There is a SECOND fitting for the mirrored machine
-- (filter_flipped_fitting). tg does the same thing --
-- `/obj/item/pipe/trinary/flippable` carries a `flipped` var its
-- `attack_self` turns over -- and the two are one item there only
-- because a click in hand can flip it. Alt+click rotation turns the
-- whole fitting but does not exchange its inlet and outlet, so the two
-- recipes still represent the honest two layouts.
local content = {
    id = "filter_fitting",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.filter_fitting.name",
    name = "filter fitting",
    hint_tags = { "pipe_part" },
    sprite = "filter_fitting",
    category = "fittings",
    -- tg's `inhand_icon_state = "buildpipe"` for the whole
    -- /obj/item/pipe family (construction.dm:19).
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
