local physical_profiles = require("@lib/physical_profiles")
local pipe_layer_cycle = require("@lib/pipe_layer_cycle")

-- A brass liquid pump, in your hands: bolts down into a pipe run with a wrench.
local content = {
    id = "liquid_pump_fitting",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.liquid_pump_fitting.name",
    name = "liquid pump fitting",
    hint_tags = { "pipe_part" },
    sprite = "liquid_pump_loose",
    category = "fittings",
    inhand_sprite = { "held_pipe_l", "held_pipe_r" },
    modes = 5,
    mode = 2,
    gestures = pipe_layer_cycle.FITTING_GESTURES,
    actions = pipe_layer_cycle.fitting_rows(),
}

if sim ~= nil then
    pipe_layer_cycle.attach_fitting(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    )
end

return content
