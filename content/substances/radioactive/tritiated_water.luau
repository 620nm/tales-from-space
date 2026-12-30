-- Tritiated water: T2O, the radioactive water formed when tritium burns
-- (`2 T2 + O2 -> 2 T2O`) and the liquid hazard of contaminated wash-water.
--
-- interactions we know exist but don't need:
--   T2O + H2O <-> 2 HTO: isotopic proton exchange is not modeled; both
--     molecules keep separate rows in mixtures
--
-- Physics (Jones, J. Chem. Phys. 48 (1968) 207; Goldblatt 1964; CRC Handbook
-- 97th ed.; NNDC / ENSDF):
--   * molar mass 22.0 g/mol (real T2O is 22.031 g/mol; rounded to 22.0 so
--     `2 T2 (6.0) + O2 (32.0) -> 2 T2O (22.0)` balances mass exactly --
--     docs/RADIATION.md, tritium & T2O rounding).
--   * phase curve (Jones 1968): melts at 277.64 K (+4.49 C), boils at
--     374.66 K (+101.51 C), l_vap 42.36 kJ/mol; l_fus 6.28 kJ/mol (D2O/T2O
--     estimate, CRC).
--   * cv per phase: solid 42.0, liquid 84.0, gas 28.0 J/(mol*K) (heavy-water
--     estimates from D2O liquid Cp 84.35, CRC, and H2O's 38/75.3/26.9).
--   * density: liquid 1.214 g/mL at 25 C (Goldblatt 1964 / CRC); solid 1.11
--     g/mL (scaled from H2O ice 0.917 * 22.03 / 18.015).
--   * flow: viscosity 1.32 mPa*s (scaled above D2O's 1.25 mPa*s at 20 C,
--     CRC), surface tension 72.5 mN/m, contact angle 75 deg (matches water).
--   * decay: two tritium nuclei per T2O molecule, identical per-mole decay
--     to `tritium` (T2): half-life 12.32 yr = 3.887896e8 s, 2 * 5.682 keV
--     average beta energy = 1.096459e9 J/mol (1.955 W/mol; NNDC / ICRP 107).
--     Decays to `2 helium` (He-3 lumped into `helium`, docs/RADIATION.md) +
--     `0.5 o2`.
--   * `metabolism_rate = 0`: biological half-life of body water (~10 d,
--     ICRP 134) far exceeds a shift; moles stay conserved (docs/RADIATION.md).
return {
    id = "tritiated_water",
    name = "tritiated water",
    molar_mass = 22.0,
    cv = { solid = 42.0, liquid = 84.0, gas = 28.0 },
    phase = { melt = 277.64, boil = 374.66, l_fus = 6280.0, l_vap = 42360.0 },
    density = { solid = 1.11, liquid = 1.214 },
    flow = {
        viscosity = 1.32,
        surface_tension = 72.5,
        contact_angle = 75,
    },
    shielding_material = "water",
    decay = {
        half_life_s = 3.887896e8,
        energy_j_per_mol = 1.096459e9,
        products = { helium = 2.0, o2 = 0.5 },
        emissions = { beta = 1.0 },
    },
    color = "#7FD4B0",
    appearance = {
        liquid = { profile = "puddle", tint = "#5CC8A8" },
        solid = { profile = "crystalline", tint = "#B8ECE0" },
    },
    visible = { mol_per_m3 = 0.25, factor = 20, tint = "#D8F2EA", visual_layer = "gas_haze" },
    dangerous = true,
    relevance = 10,
    group = "volatile",
    metabolism_rate = 0,
    -- NFPA 704 for tritiated water: internal beta hazard, non-flammable.
    hazard = { health = 3, fire = 0, instability = 0, special = "radioactive" },
}
