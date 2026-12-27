-- Tholin slurry: C14H29N3, the opaque liquid in the cryo world's basins.
--
-- interactions we use:
--   C14H29N3(l) -> (CH2)8 + 2 CH4 + 2 HCN + NH3 + 2 C (tholin_slurry_cracking)
--   4 C14H29N3(l) + 85 O2(g) -> 56 CO2 + 58 H2O + 6 N2 (tholin_slurry_autoignition)
--
-- The effective formula accounts for a mole of industrial feed. The pour
-- point is about 165 K. A phase diagram would require a vapor line, but
-- this material decomposes near 520 K instead of boiling. Treat it as a
-- liquid throughout the modeled range. Dry HCN polymer is separate.
return {
    id = "tholin_slurry",
    name = "tholin slurry",
    molar_mass = 239.41,
    cv = 320,
    phase = { unmodeled = "liquid" },
    liquid_opaque = true,
    density = { liquid = 1.05 },
    -- Ten times the viscosity of the crude oil cargo.
    flow = { viscosity = 100, surface_tension = 35, contact_angle = 30 },
    color = "#1E1518",
    appearance = { liquid = { profile = "slurry", tint = "#1E1518" } },
    group = "other",
    hazard = { health = 2, fire = 2, instability = 1 },
}
