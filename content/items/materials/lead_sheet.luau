local physical_profiles = require("@lib/physical_profiles")
-- Heavy rolled lead sheets for lining radiation bulkheads (`lead_wall` on a
-- bolted `girder`).
return {
    id = "lead_sheet",
    category = "materials/sheets",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.lead_sheet.name",
    name = "lead sheets",
    sprite = "lead_sheet",
    inhand_sprite = { "held_lead_sheet_l", "held_lead_sheet_r" },
    pickup_sound = "metal_pickup",
    drop_sound = "metal_drop",
    stack = 50,
    -- 2.5 cm solid rolled lead sheet (11340 kg/m3, CRC Handbook -> 283.5 kg/m2);
    -- two sheets line a girder into a 5.0 cm (567 kg/m2) `lead_wall`.
    shielding = { { material = "lead", kg_per_m2 = 284 } },
    examine = {
        flavor = "Dense sheets of rolled lead (284 kg/m2 each). Two sheets "
            .. "line a bolted girder into a 5 cm lead radiation wall that "
            .. "cuts hard gamma rays to under two percent.",
    },
}
