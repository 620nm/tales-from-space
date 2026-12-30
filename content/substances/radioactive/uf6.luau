-- Uranium hexafluoride: the cascade's working gas, and a white
-- crystalline solid on any deck this station keeps at room temperature.
--
-- interactions we know exist but don't need:
--   UF6 + 2 H2O -> UO2F2 + 4 HF: no HF or uranyl fluoride substance exists
--
-- Physics:
--   * molar mass 352.02 g/mol (NIST Chemistry WebBook, CAS 7783-81-5).
--   * The phase spelling is `triple` because UF6 has no liquid at one
--     atmosphere at all: triple point 337.2 K at 151.7 kPa (64 C,
--     1134 mmHg -- Oliver, Milton & Grisard, "The Vapor Pressure and
--     Critical Constants of Uranium Hexafluoride", JACS 75 (1953)
--     2827-2829), critical temperature 503.35 K (230.2 C, same paper),
--     subliming at 329.8 K (56.6 C) at 101 kPa (USEC-651,
--     tabulated in NRC ML22327A183). One atmosphere crosses the
--     SUBLIMATION line, so a canister of it cracked in a corridor
--     leaves frost, never a puddle.
--   * l_vap = 29.5e3 J/mol is NIST WebBook's phase-change entry (at
--     352 K, from Oliver et al. 1953). l_fus = 19.2e3 J/mol is the
--     commonly tabulated triple-point fusion enthalpy; no primary
--     source verified here, so treat it as an ESTIMATE.
--   * cv per phase, J/(mol·K) -- TfS tuning, chosen in the JANAF
--     ballpark but not verified against a primary source. The solid
--     number is what a classical crystal must be: 7 atoms x 3R
--     Dulong-Petit = 7 x 24.94 = 174.6, and a real solid sits a little
--     under its classical limit, so 166. The gas pays 3R = 24.9 for
--     translation and rotation and the rest is vibration waking up, so
--     130; the liquid between the two, 188.
--   * solid density 5.09 g/mL at 20 C (USEC-651, NRC ML22327A183).
--
-- `decay` -- TfS tuning (docs/RADIATION.md, uranium half-life & gamma share).
-- Real U-238 has a 4.468e9 yr (1.410e17 s) half-life and ~3.0e-6 W/mol decay
-- power (NNDC / ENSDF): nothing. Here UF6 stays hotter than life at 25 W/mol
-- using real U-238 Q_alpha = 4.270 MeV (`4.119924e11 J/mol`), which fixes the
-- tuned half-life at 362.0 yr (`1.1422851e10 s`): a 40-mol fill emits 1000 W,
-- warming a sealed room ~0.3 K/min -- warm on a gauge fast, dangerous over a
-- long tour, never a bomb.
--   * products: `radium = 1.0, fluorine = 3.0, helium = 3.0`, eliding
--     Th-234 -> Pa-234m -> U-234 -> Th-230 straight to Ra-226 while
--     conserving fluorine and all three alpha/helium steps (docs/RADIATION.md).
--   * emissions: `alpha = 0.983` (4.198 / 4.270 MeV alpha kinetic energy;
--     1.7% recoil stays as prompt heat and emitted alpha self-absorbs in room
--     UF6 so room thermal power stays 25.0 W/mol) and tuned `gamma = 0.00002`
--     (20 ppm): 40 mol bare at 1 m reads 17.6 mGy/h (~15 mGy/h through steel)
--     rather than an instant-kill 7.7 Gy/h at 1% (docs/RADIATION.md).
--   * `metabolism_rate = 0`: uranium stays conserved in circulation for
--     chelation rather than vanishing on the 2 s metabolism clock.
--
-- `visible.tint` is a GAMEPLAY CALL: real UF6 gas is colorless and the
-- solid is white. The faintest green-white is what a cloud of it wears
-- so the hazard overlay can say "this room is not air" without hiding
-- the floor (the water.luau steam argument, one saturation step over).
--
-- It earns a file because a mapper reaches for it: an enrichment wing,
-- a cascade hall, a cylinder yard are all rooms somebody will draw.
return {
    id = "uf6",
    name = "uranium hexafluoride",
    molar_mass = 352.02,
    cv = { solid = 166.0, liquid = 188.0, gas = 130.0 },
    phase = { triple = { t = 337.2, kpa = 151.7 }, l_fus = 19.2e3, l_vap = 29.5e3, critical = 503.35 },
    shielding_material = "uranium",
    decay = {
        half_life_s = 1.1422851e10,
        energy_j_per_mol = 4.119924e11,
        products = { radium = 1.0, fluorine = 3.0, helium = 3.0 },
        emissions = { alpha = 0.983, gamma = 0.00002 },
    },
    density = { solid = 5.09 },
    visible = { mol_per_m3 = 0.25, factor = 20, tint = "#E9F2E4", visual_layer = "gas_haze" },
    -- Twelve times the air by mass: it pools and billows as a cloud.
    appearance = { gas = "cloud" },
    -- Swatch color in matter readouts and blend lists (tales-from-space.gpl
    -- `service-green-4`): uranium yellow-green, distinct from radium (#00CC00),
    -- chlorine (#FFFB89), and air grays.
    color = "#8CC152",
    -- Where this sits in a tool that offers every substance there is
    -- (docs/MAP-PROPERTIES.md, the recipe panel). With the other poisons,
    -- between nitrous oxide (60) and tritium (40).
    relevance = 50,
    dangerous = true,
    metabolism_rate = 0,
    group = "poison",
    -- What a placard says about this substance alone
    -- (docs/chemistry/substances.md, `hazard`).
    -- Fictional: a corrosive radiotoxic heavy-metal fluoride; the fire
    -- scale stays zero because it does not burn, and the instability is
    -- the HF it makes with any water it finds.
    hazard = { health = 3, fire = 0, instability = 1, special = "radioactive" },
}
