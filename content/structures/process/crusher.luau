local action_rules = require("@lib/action_rules")
local crusher = require("@lib/process/crusher")
local ui_label = require("@lib/ui_label")

-- A hydraulic crusher, 32x64. The painted marks of its art
-- (`assets/sprites/95-process-machines.ron`, docs/art-reference/rig-marks-guide.md)
-- seat the load on the lower piston, time the crush and place the sparks.
-- The state is the switch: `strike` while it runs, `idle` while it does not.
return {
    id = "crusher",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.crusher.name",
    name = "hydraulic crusher",
    sprite = "crusher_idle",
    script = "crusher",
    occupancy = { "machine" },
    examine = {
        flavor = "A two-piston press with a scarred steel bed and a pressure gauge that never quite settles.",
    },
    states = { crusher.IDLE, crusher.STRIKE },
    state_sprites = {
        [crusher.IDLE] = "crusher_idle",
        [crusher.STRIKE] = "crusher_strike",
    },
    seats = { [crusher.SEAT] = { shows = true } },
    rig = {
        points = { bed = { seat = crusher.SEAT, turn = "fixed" } },
        cues = {
            [crusher.CONTACT_CUE] = { effect = crusher.SPARKS, notify = true },
        },
        plays = { [crusher.STRIKE] = { duration_s = crusher.STROKE_SECONDS } },
    },
    gestures = { "secondary" },
    interaction_labels = {
        secondary = {
            label = "lunatic/tfs:action.crusher.start",
            states = { [crusher.STRIKE] = "lunatic/tfs:action.crusher.stop" },
        },
    },
    actions = {
        {
            id = "load",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.crusher.load",
            held = action_rules.fact("held.present", true),
            uses_held = true,
        },
        {
            id = "take",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.crusher.take",
            held = action_rules.fact("held.present", false),
            refuse = {
                {
                    when = action_rules.fact("target.state", crusher.STRIKE),
                    label = ui_label.pack("lunatic/tfs:structures.crusher.running_refusal"),
                },
            },
        },
    },
}
