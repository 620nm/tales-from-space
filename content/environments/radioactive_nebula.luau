-- Persistent radioactive nebula space region: unshielded spacewalks accrue
-- steady external gamma and fast-neutron dose under a muted copper-amber
-- nebula sky while station roofs and decks attenuate interior compartments
-- (docs/RADIATION.md; tgstation `radioactive_nebula.dm`).
--
-- Calibration against `content/compositions.luau` steel floor shielding
-- (`gamma`: `mu/rho = 0.005995`, `mu_en/rho = 0.003074`, `w_R = 1`;
--  `neutron`: `mu/rho = 0.00214`, `mu_en/rho = 0.012`, `w_R = 20`):
--   * Open sky (vacuum): `3.074 mSv/s` gamma + `0.720 mSv/s` neutron = `3.794 mSv/s`.
--   * Under 1 `roof_membrane` (`118 kg/m2` steel): `2.075 mSv/s` (`45.3%` cut).
--   * Under `roof_membrane` + 1 tiled deck (`275 kg/m2` steel): `0.991 mSv/s` (`73.9%` cut).
--   * Under `roof_membrane` + 2 tiled decks (`432 kg/m2` steel): `0.516 mSv/s` (`86.4%` cut,
--     below the `0.58 mSv/s` human biological-repair equilibrium for `1.0 Sv` ARS).
return {
    id = "radioactive_nebula",
    name = "radioactive nebula",
    kind = "space",
    gravity_m_s2 = 0,
    background = "space_gas_backdrop",
    sink_k = 2.7,
    insolation = 0,
    surface_temperature_k = 293.15,
    sky_light = { color = "#C49A6C", intensity = 0.78 },
    beyond = { below = "empty", above = "empty" },
    radiation = {
        gamma = 1.0,
        neutron = 0.003,
    },
    -- A ship's own map stands in the same sky (docs/gamemodes/skies.md "Aloft").
    variants = { aloft = "radioactive_nebula" },
}
