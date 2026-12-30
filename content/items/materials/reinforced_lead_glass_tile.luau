local physical_profiles = require("@lib/physical_profiles")
-- What prying up a reinforced lead glass floor returns; stack size, scatter,
-- and held art follow reinforced_glass_tile.luau.
return {
    id = "reinforced_lead_glass_tile",
    category = "materials/tiles",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.reinforced_lead_glass_tile.name",
    name = "reinforced lead glass floor tiles",
    sprite = "reinforced_lead_glass_tile",
    inhand_sprite = { "held_reinforced_glass_tile_l", "held_reinforced_glass_tile_r" },
    stack = 60,
    scatter = 3,
    -- 40 mm high-lead shielding deck glass (5100 kg/m3) + steel rods (30 kg/m2).
    shielding = {
        { material = "lead_glass", kg_per_m2 = 204 },
        { material = "steel", kg_per_m2 = 30 },
    },
    examine = {
        flavor = "Wire-reinforced amber lead-silicate glass floor tiles pried up from a shielded deck window.",
    },
}
