-- The bolted windoor frame: one clear edge that is wired, takes a door
-- circuit and is pried into the finished leaf, or cut back down
-- (tg code/game/objects/structures/windoor_assembly.dm:104-336).
local windoor_assembly = require("@lib/access/windoor_assembly")

local states = windoor_assembly.anchored_states()

return {
    id = "windoor_assembly_anchored",
    entity_class = "installed",
    visual_layer = "fixture",
    facing_visual_layers = windoor_assembly.FACING_VISUAL_LAYERS,
    name_label = "lunatic/tfs:entity.windoor_assembly_anchored.name",
    name = "anchored windoor assembly",
    sprite = "windoor_frame_left_s",
    shape = "face",
    facings = windoor_assembly.FACINGS,
    default_props = { dir = "south" },
    -- tg's frame never turns dense (:12, :329); it holds its edge clear.
    layers = { south = {} },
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
    -- Anchored uncommissioned reinforced-glass windoor frame on its edge.
    shielding = {
        { material = "glass", kg_per_m2 = 25 },
        { material = "steel", kg_per_m2 = 10 },
    },
    states = states,
    facing_sprites = windoor_assembly.facing_sprites(states),
    scripted_states = states,
    actions = windoor_assembly.anchored_actions(),
    transitions = windoor_assembly.anchored_transitions(),
    script = "windoor_assembly_anchored",
}
