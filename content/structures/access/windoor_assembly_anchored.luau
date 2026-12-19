-- The bolted windoor frame: one clear edge that is wired, takes a door
-- circuit and is pried into the finished leaf, or cut back down
-- (tg code/game/objects/structures/windoor_assembly.dm:104-336).
local windoor_assembly = require("@lib/access/windoor_assembly")

local states = windoor_assembly.anchored_states()

return {
    id = "windoor_assembly_anchored",
    entity_class = "installed",
    visual_layer = "fixture",
    -- Foreground edges draw over same-tile standing mobs; north stays behind them.
    facing_visual_layers = { south = "above_mob", east = "above_mob", west = "above_mob" },
    name_label = "lunatic/tfs:entity.windoor_assembly_anchored.name",
    name = "anchored windoor assembly",
    sprite = "windoor_frame_left_s",
    shape = "face",
    facings = windoor_assembly.FACINGS,
    default_props = { dir = "south" },
    -- tg's frame never turns dense (:12, :329); it holds its edge clear.
    layers = { south = {} },
    states = states,
    facing_sprites = windoor_assembly.facing_sprites(states),
    scripted_states = states,
    actions = windoor_assembly.anchored_actions(),
    transitions = windoor_assembly.anchored_transitions(),
    script = "windoor_assembly_anchored",
}
