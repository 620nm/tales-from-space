-- Polonium-210: the pure alpha-emitting workhorse of radioisotope power and
-- the deadliest internal poison on the shelf.
--
-- interactions we know exist but don't need:
--   Po + O2 -> PoO2: polonium radiolysis and oxidation chemistry is not modeled
--
-- Physics (NNDC / ENSDF for Po-210, AME2020, CRC Handbook 97th ed.):
--   * molar mass 209.98 g/mol (Po-210 atomic mass 209.98287 u).
--   * cv 26.4 J/(mol*K) (solid polonium near 298 K, CRC), `unmodeled` solid
--     (melts at 527 K; D2, docs/CHEMISTRY.md).
--   * density 9.196 g/mL (alpha-polonium at 20 C, CRC).
--   * decay: half-life 138.376 d = 1.19556864e7 s; Q_alpha = 5.407 MeV ->
--     5.216962e11 J/mol, giving 30.25 kW/mol = 144.0 W/g (matching measured
--     Po-210 specific heat ~140 W/g). Decays directly to stable `lead` +
--     `helium` (`Po-210 -> Pb-206 + He-4`).
--   * emissions: `alpha = 0.981` (5.304 / 5.407 MeV alpha kinetic energy;
--     1.9% Pb-206 nuclear recoil stays as prompt heat). The real 0.0012%
--     803 keV gamma branch is omitted so any sealed vessel of Po-210 reads
--     zero outside (docs/RADIATION.md, pure-alpha simplification).
--   * `metabolism_rate = 0`: biological half-life (~50 d, ICRP 137) far
--     exceeds a shift; moles stay conserved for chelation (docs/RADIATION.md).
return {
    id = "polonium",
    name = "polonium",
    molar_mass = 209.98,
    cv = 26.4,
    phase = { unmodeled = "solid" },
    density = { solid = 9.196 },
    -- Z = 84 sits beside lead (Z = 82) for self-attenuation.
    shielding_material = "lead",
    decay = {
        half_life_s = 1.19556864e7,
        energy_j_per_mol = 5.216962e11,
        products = { lead = 1.0, helium = 1.0 },
        emissions = { alpha = 0.981 },
    },
    -- Silvery-gray heavy metal in substance readouts.
    color = "#8D949E",
    dangerous = true,
    metabolism_rate = 0,
    -- NFPA 704 for polonium-210: extreme internal radiotoxin.
    hazard = { health = 4, fire = 0, instability = 1, special = "radioactive" },
}
