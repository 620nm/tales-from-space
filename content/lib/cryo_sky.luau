-- The air of the cryo-hydrocarbon world, for its ground and for the ships over
-- it: `environments/{cryo_hydrocarbon,cryo_hydrocarbon_aloft}.luau`.
--
-- Both layers hold 150 kPa at 200 K, including 0.2 kPa of toxic HCN.
-- Methane rises from 7.5 kPa at level 0 and above to 15 kPa at level -1
-- and below. Nitrogen makes up the balance. HCN snow starts at the highest
-- unroofed cell and cascades through open floors into lower basins
-- (the engine's docs/gamemodes/air-layers.md).
--
-- The snow's `extinction_per_m` is chosen from the sight it leaves.
-- Koschmieder: visibility V = 3.912 / sigma meters, and a tile is 1 m, so
-- about 9.5 tiles wants sigma = 3.912 / 9.5 = 0.41 per m. The engine caps
-- sight at floor(V) tiles: V = 3.912 / 0.41 = 9.54 m, nine tiles at full
-- intensity (the engine's docs/sim/sight-extinction.md). That is past the
-- seven tiles a crewman sees at all (`[view] radius` in mod.toml), so the
-- snow hides no part of a ship from someone near it.
--
-- The snow falls 0.01 kg/m2/s (a chosen figure: 4 cm of solid frost an
-- hour at 0.9 g/mL) in 10 s batches, 0.1 kg a tile each, until a tile holds
-- 1 cm of condensed matter (cap_m). With no losses to sublimation or wind,
-- 90 batches fill an empty tile to that cap (9 kg) in 15 minutes. A ship's
-- blast piles it up to five times that, 45 kg a tile, and half as deep for each
-- tile in under a roof: 22, 11, 6 (chosen by eye).
local SNOW = {
    blend = "hcn_snow",
    kg_per_m2_s = 0.01,
    interval_s = 10,
    cap_m = 0.01,
    drift = { depth_m = 0.05, shelter_share = 0.5 },
    extinction_per_m = 0.41,
    -- Pale blue HCN frost flakes; 2 cm, falling at 1 m/s.
    look = {
        tint = "#A8D4EA",
        particle_m = 0.02,
        fall_m_s = 1.0,
        particles_per_m2 = 40,
        -- Snow a blast lifts, chosen by eye: streaks that show the swirl round a
        -- ship and fade before they reach the end of its blast.
        loft = { flakes_per_kg = 400, height_m = 1.5, life_s = 1.6 },
    },
}

return {
    blend = "cryo_air",
    precipitation = { hcn_snow = SNOW },
    strata = {
        { id = "lowland", at_or_below = -1, blend = "cryo_low_air" },
    },
}
