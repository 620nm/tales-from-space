-- tg code/game/objects/items/emags.dm:172-198. A windoor checks for
-- charge but its override never spends one (windowdoor.dm:372-385).
local physical_profiles = require("@lib/physical_profiles")

return {
    id = "doorjack",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.doorjack.name",
    name = "airlock authentication override card",
    sprite = "doorjack",
    inhand_sprite = { "held_id_l", "held_id_r" },
    pickup_sound = "id_card_pickup",
    drop_sound = "id_card_drop",
    uses = 3,
    category = "tools",
}
