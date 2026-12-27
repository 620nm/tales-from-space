-- A conveyor lever in hand: a click on the deck stands it there.
-- tg /obj/item/conveyor_switch_construct (conveyor.dm:602-645).
local physical_profiles = require("@lib/physical_profiles")

return {
    id = "belt_lever_fitting",
    category = "fittings",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.belt_lever_fitting.name",
    name = "conveyor lever fitting",
    sprite = "belt_lever_stopped",
    stack = 1,
    inhand_sprite = { "held_id_l", "held_id_r" },
}
