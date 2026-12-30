local physical_profiles = require("@lib/physical_profiles")

-- Raw uraninite / pitchblende ore chunk: heavy enough to offer modest
-- self-shielding (~4 mm effective uranium plus silicate host rock) while
-- emitting detectable gamma and short-range surface alpha (`docs/RADIATION.md`).
return {
    id = "uranium_ore",
    category = "materials/sheets",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.uranium_ore.name",
    name = "uranium ore",
    sprite = "uranium_ore",
    pickup_sound = "metal_pickup",
    drop_sound = "metal_drop",
    -- ~4 mm effective U-238 ore vein (18950 kg/m3 -> 75 kg/m2) in host silicate rock (25 kg/m2).
    shielding = {
        { material = "uranium", kg_per_m2 = 75 },
        { material = "rock", kg_per_m2 = 25 },
    },
    -- Tuned pack uranium gamma line (0.008 W -> ~1.94 uGy/s = 7.0 mGy/h at 1 m)
    -- plus short-range surface alpha stopped by ambient air.
    emits = {
        gamma = 0.008,
        alpha = 0.15,
    },
    examine = {
        flavor = "A heavy lump of dark uraninite ore veined with dull olive-green "
            .. "mineral streaks. Warm and faintly radioactive.",
    },
}
