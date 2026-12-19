local physical_profiles = require("@lib/physical_profiles")
local turning = require("@lib/turning")

-- A life support power unit, in your hands before bolting it into a pipe run.
local content = {
    id = "life_support_power_unit_fitting",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.life_support_power_unit_fitting.name",
    name = "life support power unit fitting",
    hint_tags = { "pipe_part" },
    sprite = "lspu_unpowered_ns",
    category = "fittings",
    inhand_sprite = { "held_pipe_l", "held_pipe_r" },
    gestures = turning.GESTURES,
    actions = turning.rows(),
}

if sim ~= nil then
    turning.attach(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id }),
        { route = "self" }
    )
end

return content
