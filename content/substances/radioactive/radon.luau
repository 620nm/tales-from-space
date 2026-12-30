-- Radon-222: heavy radioactive noble gas born from radium decay.
--
-- Physics (NNDC / ENSDF for Rn-222, AME2020, NIST-JANAF):
--   * molar mass 222.0 g/mol (Rn-222 atomic mass 222.0176 u).
--   * cv 12.47 J/(mol*K), exact monatomic ideal gas 3R/2 = 12.4717 J/(mol*K).
--   * `gas_only`: boils at 211.5 K (-61.7 C), permanent gas at station
--     temperatures.
--   * decay: half-life 3.8235 d = 3.303504e5 s; Q_alpha = 5.590 MeV ->
--     5.393530e11 J/mol (1.132 MW/mol).
--   * products: elides the short-lived Po-218 -> Pb-214 -> Bi-214 -> Po-214
--     and Pb-210 -> Bi-210 steps straight to `polonium` (`Po-210`) + 3
--     `helium` (conserving the three alpha decays between Rn-222 and Po-210;
--     docs/RADIATION.md, elided heavy-chain daughters).
--   * emissions: `alpha = 0.982` (5.489 / 5.590 MeV alpha kinetic energy;
--     1.8% recoil stays as prompt heat). The real 0.076% 510 keV gamma
--     branch is omitted so a sealed can of radon reads zero outside
--     (docs/RADIATION.md, pure-alpha simplification).
--   * `metabolism_rate = 0`: inhaled radon stays conserved in circulation
--     rather than vanishing on the 2 s metabolism clock (docs/RADIATION.md).
return {
    id = "radon",
    name = "radon",
    molar_mass = 222.0,
    cv = 12.47,
    phase = "gas_only",
    -- Z = 86 sits closest to lead (Z = 82) in mass attenuation.
    shielding_material = "lead",
    decay = {
        half_life_s = 3.303504e5,
        energy_j_per_mol = 5.393530e11,
        products = { polonium = 1.0, helium = 3.0 },
        emissions = { alpha = 0.982 },
    },
    -- Colorless in reality; muted pale green swatch for analyzers.
    color = "#A6C88A",
    dangerous = true,
    relevance = 25,
    group = "poison",
    metabolism_rate = 0,
    -- NFPA 704 for radon-222: extreme inhalation alpha hazard.
    hazard = { health = 4, fire = 0, instability = 0, special = "radioactive" },
}
