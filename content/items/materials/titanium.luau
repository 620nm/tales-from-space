local physical_profiles = require("@lib/physical_profiles")
-- What a shuttle's hull is plated with (tg mineral.dm:300-316). What it builds is
-- written where it is built: on a girder (girder.luau).
return {
    id = "titanium",
    category = "materials/sheets",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.titanium.name",
    name = "titanium sheets",
    sprite = "titanium",
    inhand_sprite = { "held_titanium_l", "held_titanium_r" },
    pickup_sound = "metal_pickup",
    drop_sound = "metal_drop",
    stack = 50,
    -- 15 mm titanium alloy hull sheet (4506 kg/m3, CRC Handbook -> 67.6 kg/m2).
    shielding = { { material = "titanium", kg_per_m2 = 68 } },
}
