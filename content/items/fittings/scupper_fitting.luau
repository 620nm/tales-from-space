local action_rules = require("@lib/action_rules")
local material_build = require("@lib/material_build")
local physical_profiles = require("@lib/physical_profiles")
local pipe_layer_cycle = require("@lib/pipe_layer_cycle")

-- A scupper, in your hands: hold it and hang it on the wall beside you.
local content = {
    id = "scupper_fitting",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.scupper_fitting.name",
    name = "scupper fitting",
    hint_tags = { "pipe_part" },
    sprite = "scupper",
    category = "fittings",
    stack = 1,
    -- An armed recipe is built over what lies there (lib/material_build.luau).
    acts_on_items = true,
    modes = 5,
    mode = 2,
    inhand_sprite = { "held_pipe_l", "held_pipe_r" },
    gestures = pipe_layer_cycle.GESTURES,
    interaction_labels = {
        self = { label = "lunatic/tfs:ui.affordance.view_interface" },
    },
    actions = {
        action_rules.self_use("view_interface"),
        pipe_layer_cycle.shift_row(),
    },
}

if sim ~= nil then
    material_build.attach(content.id, { on_gesture = pipe_layer_cycle.on_shift_secondary })
end

return content
