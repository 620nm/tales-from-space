-- Ionizing radiation storm: intense external gamma and beta sky flux beneath
-- an amber-ochre sky cast (zero atmospheric fields so the preset applies
-- cleanly to both space stations and terrestrial outposts; docs/RADIATION.md).
--
-- Calibration against `content/compositions.luau` steel floor shielding
-- (`mu_gamma/rho = 0.005995 m2/kg`, `mu_beta/rho = 8.2 m2/kg`,
-- `tissue_absorption`: gamma `0.003074`, beta `0.010 m2/kg`, `w_R = 1`):
--   * Open sky (vacuum): `0.09837` gamma + `0.02000` beta = `0.11837 Sv/s`.
--   * Open sky (1 atm air, 1.5 m half-tile): `0.09725 Sv/s` gamma (`beta` stopped).
--   * Under 1 `roof_membrane` (`118 kg/m2` steel): `0.04849 Sv/s` (`beta = 0`).
--   * Under `roof_membrane` + 1 tiled deck (`275 kg/m2` steel): `0.01892 Sv/s`.
--   * Under `roof_membrane` + 2 tiled decks (`432 kg/m2` steel): `0.00738 Sv/s`.
return {
    id = "radiation_storm",
    name = "Radiation storm",
    sky_light = { color = "#C89852", intensity = 0.72 },
    radiation = {
        gamma = 32.0,
        beta = 2.0,
    },
}
