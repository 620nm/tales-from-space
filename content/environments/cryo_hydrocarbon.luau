-- A frozen world under a methane sky: 94 K, standard gravity, 1.5 bar of
-- nitrogen and methane over water ice, with liquid methane-ethane seas in
-- its basins. The pressure is harmless; the cold and the missing oxygen
-- are not.
--
-- Balanced like `mars_surface`: `sink_k` equals `surface_temperature_k` and
-- `insolation` is 0, so dry ground sleeps.
--
-- Two air layers (the engine's docs/gamemodes/air-layers.md). Level 0 and
-- up take `cryo_air`, 7.5 kPa of methane with HCN snow starting at the
-- highest unroofed cell and cascading through open floors into lower
-- basins; level -1 and below take `cryo_low_air`, 15 kPa, near its dew
-- line. Both are at 94 K, as every layer must be.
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
-- 1 cm of condensed matter (cap_m): 9 kg, 90 batches, 15 minutes.
local SNOW = {
    blend = "hcn_snow",
    kg_per_m2_s = 0.01,
    interval_s = 10,
    cap_m = 0.01,
    extinction_per_m = 0.41,
    -- Pale blue HCN frost flakes; 2 cm, falling at 1 m/s.
    look = {
        tint = "#A8D4EA",
        particle_m = 0.02,
        fall_m_s = 1.0,
        particles_per_m2 = 40,
        -- Snow a blast lifts, chosen by eye: streaks that show the swirl round a
        -- ship and fade before they reach the end of its blast.
        loft = { flakes_per_kg = 120, height_m = 1.5, life_s = 1.6 },
    },
}

return {
    id = "cryo_hydrocarbon",
    name = "Cryo-hydrocarbon world",
    kind = "terrestrial",
    meets = { "gravity" },
    gravity_m_s2 = 9.80665,
    sink_k = 94.0,
    insolation = 0,
    surface_temperature_k = 94.0,
    atmosphere = {
        blend = "cryo_air",
        fallout = SNOW,
        strata = {
            { id = "lowland", at_or_below = -1, blend = "cryo_low_air" },
        },
    },
    -- The ground generated under a map: sheet ice on top, ice bedrock
    -- below and wherever a map's `rock` hint stands one up.
    ground = { surface = "sheet_ice", deep = "ice_bedrock", rock = "ice_bedrock" },
    beyond = { below = "closed", above = "empty" },
    sides_open_from = 0,
}
