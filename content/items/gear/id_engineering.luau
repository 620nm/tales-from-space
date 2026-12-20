local action_rules = require("@lib/action_rules")
local physical_profiles = require("@lib/physical_profiles")

local content = {
    id = "id_engineering",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.id_engineering.name",
    name = "engineering ID card",
    sprite = "id",
    slot = "id",
    inhand_sprite = { "held_id_l", "held_id_r" },
    -- tg cards_ids.dm:29-30, shared by every card.
    pickup_sound = "id_card_pickup",
    drop_sound = "id_card_drop",
    -- What a card reader calls this while a hand holds it.
    hint_tags = { "card" },
    grants = "station.engineering",
    actions = { action_rules.self_use("view_crew_record") },
}

if sim ~= nil then
    local crew_record = require("@lib/crew/crew_record")
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("interaction.use", { kind = "replace", route = "self" }, crew_record.on_self_use)
end

return content
