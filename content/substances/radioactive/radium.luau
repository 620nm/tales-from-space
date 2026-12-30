-- Radium: the alkaline earth metal nobody should be holding. NOT on
-- the dispenser shelf, though tg lists it there -- a tap that pours
-- radium into an open beaker is not a thing a station's chemistry
-- bench should offer. It arrives in a bottle.
--
-- interactions we know exist but don't need:
--   Ra + 2 H2O -> Ra(OH)2 + H2: alkaline-earth hydrolysis is not modeled
--
-- Real molar mass (226.0 g/mol for Ra-226), and the heat capacity is
-- Dulong-Petit's 3R = 24.9 J/(mol*K) -- the shelf's convention for an
-- element whose measured figure nobody needs (D2, docs/CHEMISTRY.md).
-- An authored `unmodeled` rest phase by the same decision: radium melts
-- at 973 K, which the chamber can reach and which no rule reads.
--
-- Decay (NNDC / ENSDF, ICRP Publication 107; docs/RADIATION.md, radium
-- secular-equilibrium lumping):
--   * half-life 1600 yr = 5.049216e10 s (`lambda = 1.37278e-11 /s`).
--   * energy_j_per_mol = 2.605104e12 J/mol (27.0 MeV recoverable Q-value
--     minus beta antineutrinos across the Ra-226 -> Rn-222 -> Po-218 ->
--     Pb-214 -> Bi-214 -> Po-214 -> Pb-210 secular-equilibrium chain; gives
--     0.1582 W/g, matching measured calorimetry ~137 cal/h = 0.159 W/g).
--   * emissions: `alpha = 0.883` (23.84 MeV across four alphas), `beta =
--     0.035` (0.94 MeV avg across Pb-214/Bi-214), `gamma = 0.0654`
--     (1.765 MeV photon sum across Ra-226/Pb-214/Bi-214, ICRP 107; 1.66%
--     nuclear recoil stays as prompt heat). One gram (1/226 mol) at 1 m in
--     open air reads 9.04-9.11 mGy/h (within 11.2% of the 8.2 mGy/h
--     aged-radium benchmark) and one quarter of that at 2 m.
--   * products: `radon = 1.0, helium = 1.0` (`Ra-226 -> Rn-222 + He-4`).
--   * `metabolism_rate = 0`: bone-seeking heavy metal (biological half-life
--     decades, ICRP 137); conserved for chelation (docs/RADIATION.md).
-- tg: /datum/reagent/uranium/radium (other_reagents.dm:1312).
return {
    id = "radium",
    name = "radium",
    molar_mass = 226.0,
    cv = 24.9,
    phase = { unmodeled = "solid" },
    -- Real radium, 5.5 g/mL.
    density = { solid = 5.5 },
    -- Z = 88 sits closest to uranium (Z = 92) for self-attenuation.
    shielding_material = "uranium",
    decay = {
        half_life_s = 5.049216e10,
        energy_j_per_mol = 2.605104e12,
        products = { radon = 1.0, helium = 1.0 },
        emissions = { alpha = 0.883, beta = 0.035, gamma = 0.0654 },
    },
    -- What it looks like through glass (tg: other_reagents.dm:1315).
    color = "#00CC00",
    -- A thing the station is built to keep away from itself.
    dangerous = true,
    metabolism_rate = 0,
    -- What a placard says about this substance alone
    -- (docs/chemistry/substances.md, `hazard`).
    -- NFPA 704 for radium: the metal nobody should be holding.
    hazard = { health = 4, fire = 0, instability = 1, special = "radioactive" },
}
