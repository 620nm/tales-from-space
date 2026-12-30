-- Lead: stable terminal daughter of the uranium-radium decay series and the
-- classic gamma shield.
--
-- interactions we know exist but don't need:
--   Pb + acids -> lead salts: no lead-salt synthesis recipes exist
--
-- Physics (IUPAC, NIST-JANAF, CRC Handbook 97th ed.):
--   * molar mass 207.2 g/mol (standard atomic weight of natural Pb; serves
--     as the stable Pb-206 daughter of `polonium` decay so one species covers
--     the element -- docs/RADIATION.md, elided heavy-chain daughters).
--   * cv 26.65 J/(mol*K) (solid Pb Cp at 298.15 K, CRC), `unmodeled` solid
--     (melts at 600.6 K; D2, docs/CHEMISTRY.md).
--   * density 11.34 g/mL (real lead at 20 C, CRC).
--   * `metabolism_rate = 0`: heavy metal retained in tissue rather than
--     destroyed on the 2 s metabolism clock (docs/RADIATION.md).
return {
    id = "lead",
    name = "lead",
    molar_mass = 207.2,
    cv = 26.65,
    phase = { unmodeled = "solid" },
    density = { solid = 11.34 },
    shielding_material = "lead",
    -- Dull blue-gray metal, distinct from iron (#606060) and aluminium (#A8A8A8).
    color = "#4B5262",
    metabolism_rate = 0,
    -- NFPA 704 for lead dust and compounds: chronic toxic heavy metal.
    hazard = { health = 3, fire = 0, instability = 0, special = "skull" },
}
