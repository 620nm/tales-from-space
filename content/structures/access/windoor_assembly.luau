-- The loose windoor frame: five sheets of reinforced glass, turned and
-- flipped by hand, then bolted onto one edge as windoor_assembly_anchored
-- (tg code/game/objects/structures/windoor_assembly.dm:1-44,209-268). A face
-- cannot be loose, so bolting swaps it for the face frame.
local turning = require("@lib/turning")
local windoor_assembly = require("@lib/access/windoor_assembly")

local states = windoor_assembly.loose_states()

return {
    id = "windoor_assembly",
    entity_class = "installed",
    visual_layer = "fixture",
    facing_visual_layers = windoor_assembly.FACING_VISUAL_LAYERS,
    name_label = "lunatic/tfs:entity.windoor_assembly.name",
    name = "windoor assembly",
    sprite = "windoor_frame_left_s",
    -- tg's `density = FALSE` (:12): nothing stops on a loose frame.
    occupancy = {},
    structural_response = {
        capacity = 20,
        impact = 1,
        absorb = 0,
        thresholds = {
            {
                id = "destroyed",
                remaining = 0,
                becomes = {
                    despawn = true,
                    drops = { { prototype = "shard", quantity = 2 } },
                },
            },
        },
    },
    -- Partial unmounted reinforced-glass door frame.
    shielding = {
        { material = "glass", kg_per_m2 = 25 },
        { material = "steel", kg_per_m2 = 10 },
    },
    states = states,
    loose = states,
    facings = windoor_assembly.FACINGS,
    facing_sprites = windoor_assembly.facing_sprites(states),
    state_sprites = windoor_assembly.resting_sprites(states),
    scripted_states = states,
    -- Pack-tuned, as `table_frame`: tg gives the frame no mass.
    motion_response = {
        mass = 50.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.45,
        public_contacts = true,
    },
    -- glass.dm:153-154: five sheets and no wait.
    build = {
        on = { "component:station_base" },
        with = { rglass = 5 },
        secs = 0.0,
        done = "lunatic/tfs:lib.windoor_assembly.built",
    },
    gestures = { turning.GESTURES[1], turning.GESTURES[2], "secondary" },
    interaction_labels = windoor_assembly.loose_labels(),
    actions = windoor_assembly.loose_actions(),
    transitions = windoor_assembly.loose_transitions(),
    script = "windoor_assembly",
}
