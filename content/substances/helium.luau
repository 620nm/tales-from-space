-- Helium: He, cryogenic noble gas for cooling superconducting equipment.
--
-- interactions we know exist but don't need:
--   He-4 superfluid lambda transition at 2.17 K: sits below the 2.7 K
--     cosmic background floor, so the pack never enters the He II regime
--   helium reactions: noble gas, inert under station
--     conditions
--
-- Physics from NIST Chemistry WebBook (C7440597, thermophysical fluid
-- properties of helium-4):
--   * molar mass 4.0026 g/mol (IUPAC standard atomic weight 4.002602).
--   * gas cv 12.47 J/(mol·K) (monatomic ideal gas 3/2 R; NIST Cp =
--     20.786 J/(mol·K), Cv = Cp - R = 12.47 J/(mol·K)).
--   * liquid cv 18.0 J/(mol·K) (approximate saturated liquid heat
--     capacity near 4.22 K: cp ~ 4.48 J/(g·K) * 4.0026 g/mol = 17.9).
--   * solid cv 12.5 J/(mol·K) (approximate; solid helium is unreachable
--     above the engine's 2.7 K TCMB floor).
--   * phase diagram: normal boiling point 4.22 K at 101.325 kPa
--     (NIST 4.222 K), critical temperature 5.19 K (NIST 5.1953 K),
--     latent heat of vaporization 83 J/mol at 4.22 K (NIST 82.9 J/mol).
--     He-4 does not freeze at atmospheric pressure (solidifies only
--     above ~2.5 MPa with delta H_fus ~ 14 J/mol near the melting
--     curve minimum, CRC / Swenson); `melt = 1.0` K matches the
--     engine's `T_MIN_K = 1.0` phase admission rail while staying below
--     the 2.7 K TCMB floor so helium never freezes in play.
--   * Latent heat L(T) = l_vap + (cv_gas - cv_liq) * (T - t_boil)
--     = 83 - 5.53 * (T - 4.22): 91.4 J/mol at 2.7 K, 83.0 at 4.22 K,
--     and 77.6 J/mol at 5.19 K (strictly positive across the whole
--     liquid-vapor window).
--   * Vapor line at 3.0 K: Psat(3.0) = 101.325 * exp((-83/8.314) *
--     (1/3.0 - 1/4.22)) = 38.7 kPa; at 2.7 K: Psat(2.7) = 26.8 kPa.
--   * Liquid density 0.125 g/mL at 4.22 K (NIST 0.12497 g/mL); solid
--     density 0.21 g/mL approximate under ~2.5 MPa (CRC).
--   * Liquid flow near 4.22 K (NIST / Donnelly & Barenghi): viscosity
--     0.0032 mPa·s (3.17 uPa·s), surface tension 0.10 mN/m, wetting
--     contact angle 5 deg.
return {
    id = "helium",
    name = "helium",
    molar_mass = 4.0026,
    cv = { solid = 12.5, liquid = 18.0, gas = 12.47 },
    phase = { melt = 1.0, boil = 4.22, l_fus = 14, l_vap = 83, critical = 5.19 },
    density = { solid = 0.21, liquid = 0.125 },
    -- Normal liquid He-4 near 4.22 K (NIST / Donnelly & Barenghi).
    flow = { viscosity = 0.0032, surface_tension = 0.10, contact_angle = 5 },
    color = "#808080",
    -- Clear, colorless cryogenic liquid; frost would be white if reachable.
    appearance = {
        liquid = { profile = "puddle", tint = "#DCE8F2" },
        solid = { profile = "crystalline", tint = "#F0F4F6" },
    },
    -- Cryogenic specialty gas, below atmospheric mainstays and above hydrogen.
    relevance = 40,
    group = "atmospheric",
    -- Decay daughter of alpha emitters (Ra-226, Rn-222, Po-210); inert in
    -- the body, so metabolism_rate stays zero.
    metabolism_rate = 0,
    -- NFPA 704 for helium: non-toxic, non-flammable, chemically stable simple
    -- asphyxiant once it displaces oxygen below breathable partial pressure.
    hazard = { health = 0, fire = 0, instability = 0, special = "asphyxiant", above = 0.85 },
}
