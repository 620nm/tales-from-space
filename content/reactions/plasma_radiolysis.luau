-- Gamma radiolysis of plasma gas into tritium fuel.
--
-- interactions we use:
--   plasma(g) -> T2(g) (plasma_radiolysis)
--
-- Driven solely by ionizing gamma dose (`RateModel::DoseDriven`,
-- `docs/radiation/schemas.md` §4): un-irradiated cells and vessels skip this
-- rule completely (`any_rule_ready` returns false), keeping zero-radiation
-- mixtures asleep.
--
-- Calibration (`crates/lunatic-sim/src/radiation/absorbed_pass.rs`):
--   * `plasma` molar mass is 120 g/mol (`0.12 kg/mol`, `substances/plasma.luau`),
--     `tritium` (`T2`) is 6.0 g/mol (`substances/radioactive/tritium.luau`), and `gamma`
--     soft-tissue absorption is `0.003074 m2/kg` (`content/radiations.luau`).
--   * For an out-of-world `MatterStore` vessel, `absorbed_dose_gy = flux_gamma *
--     dt_s * 0.003074` and `proposed_extent = absorbed_dose_gy * m_plasma *
--     moles_per_joule`, giving fractional conversion `flux_gamma * dt_s *
--     0.003074 * 0.12 * moles_per_joule`.
--   * With `moles_per_joule = 5.0e-4` (`0.0005 mol/J`):
--       - 100 kW gamma at 1 m (`~7.90 kW/m2`, `~24.3 Gy/s`): `~0.146%/s`
--         (`~0.73%` over 5 s).
--       - 1 MW gamma at 1 m (`~79.0 kW/m2`, `~243 Gy/s`): `~1.46%/s`
--         (`~7.1%` over 5 s), clearly measurable across several passes without
--         instant total exhaustion.
--       - 1 g Ra-226 at 1 m (`~0.817 mW/m2`, `~2.51e-6 Gy/s`): `~1.5e-10/s`
--         (negligible background).
--   * Endothermic `energy = -1000.0` J/mol draws radiolysis bond energy from
--     `remaining_j` (`2000 J/mol` absorbed in pure plasma), avoiding free heat.
--   * Conserves total gas moles (`1:1`) so rigid tank pressure remains stable;
--     fictional plasma-to-tritium mass departure matches
--     `plasma_fire_supersaturated.luau` (`docs/RADIATION.md`).
return {
    id = "plasma_radiolysis",
    priority = "formation",
    reactants = { ["plasma:gas"] = 1.0 },
    products = { ["tritium:gas"] = 1.0 },
    energy = -1000.0,
    rate = {
        dose = {
            kind = "gamma",
            moles_per_joule = 5.0e-4,
        },
    },
}
