-- Uranium: dense, hot heavy metal (U-238) that both shields and irradiates.
--
-- interactions we know exist but don't need:
--   U + 3 F2 -> UF6: enrichment fluorination is not modeled on the bench
--   U + O2 -> UO2 / U3O8: pyrophoric dust oxidation is not modeled
--
-- Physics (IUPAC, NIST-JANAF, CRC Handbook 97th ed., NNDC / ENSDF):
--   * molar mass 238.03 g/mol (standard atomic weight of U-238 / natural U).
--   * cv 27.67 J/(mol*K) (alpha-uranium Cp at 298.15 K, CRC), `unmodeled`
--     solid (melts at 1405 K; D2, docs/CHEMISTRY.md).
--   * density 19.05 g/mL (alpha-uranium at 25 C, CRC).
--   * `decay` -- TfS tuning (docs/RADIATION.md, uranium half-life & gamma
--     share): real U-238 has a 4.468e9 yr (1.410e17 s) half-life and emits
--     ~3.0e-6 W/mol. Here uranium shares `uf6`'s gameplay tuning of 25 W/mol
--     at real U-238 Q_alpha = 4.270 MeV (`4.119924e11 J/mol`), giving a
--     tuned half-life of 362.0 yr (`1.1422851e10 s`).
--   * products: elides Th-234 -> Pa-234m -> U-234 -> Th-230 straight to
--     `radium` (`Ra-226`) + 3 `helium`, conserving all three alpha steps
--     between U-238 and Ra-226 (docs/RADIATION.md, elided heavy-chain
--     daughters).
--   * emissions: `alpha = 0.983` (4.198 / 4.270 MeV alpha kinetic energy;
--     1.7% recoil stays as prompt heat) and tuned `gamma = 0.00002` (20 ppm,
--     matching `uf6.luau`: readable on a Geiger counter without turning bulk
--     fuel into an instant-kill gamma bomb).
--   * `metabolism_rate = 0`: retained heavy metal; conserved for chelation
--     (docs/RADIATION.md).
return {
    id = "uranium",
    name = "uranium",
    molar_mass = 238.03,
    cv = 27.67,
    phase = { unmodeled = "solid" },
    density = { solid = 19.05 },
    shielding_material = "uranium",
    decay = {
        half_life_s = 1.1422851e10,
        energy_j_per_mol = 4.119924e11,
        products = { radium = 1.0, helium = 3.0 },
        emissions = { alpha = 0.983, gamma = 0.00002 },
    },
    -- Olive-green metallic swatch, distinct from uf6 (#8CC152) and radium (#00CC00).
    color = "#5E7E46",
    dangerous = true,
    metabolism_rate = 0,
    -- NFPA 704 for uranium metal: radiotoxic heavy metal; powder is pyrophoric.
    hazard = { health = 3, fire = 2, instability = 0, special = "radioactive" },
}
