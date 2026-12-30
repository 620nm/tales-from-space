local physical_profiles = require("@lib/physical_profiles")

-- Dense rolled uranium sheets: strong gamma shielding at 18,950 kg/m3 (matching
-- `lead_sheet` areal mass at 1.5 cm thickness) that also emit steady gamma and
-- surface alpha. Stacked sheets saturate sub-linearly via 1D slab
-- self-shielding (`content/lib/radiation/uranium_and_leak.luau`).
return {
    id = "uranium_sheet",
    category = "materials/sheets",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.uranium_sheet.name",
    name = "uranium sheets",
    sprite = "uranium_sheet",
    inhand_sprite = { "held_uranium_sheet_l", "held_uranium_sheet_r" },
    pickup_sound = "metal_pickup",
    drop_sound = "metal_drop",
    stack = 50,
    -- 1.5 cm solid rolled uranium sheet (18950 kg/m3, NIST/CRC -> 284.25 kg/m2);
    -- two sheets line a girder into a 3.0 cm (568 kg/m2) `uranium_wall`.
    shielding = { { material = "uranium", kg_per_m2 = 284 } },
    -- Single-sheet surface-escaped power (0.015 W gamma -> ~3.64 uGy/s at 1 m;
    -- 0.25 W surface alpha stopped in air). Stacks self-shield on `radiation.emit`.
    emits = {
        gamma = 0.015,
        alpha = 0.25,
    },
    examine = {
        flavor = "Heavy sheets of dull olive-green uranium metal (284 kg/m2 each). "
            .. "Two sheets line a bolted girder into a dense uranium wall that "
            .. "blocks over ninety-nine percent of hard gamma rays while slowly "
            .. "irradiating its own surroundings.",
    },
}
