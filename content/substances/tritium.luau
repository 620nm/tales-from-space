-- Tritium: T2, the radioactive hydrogen gas a supersaturated plasma fire makes.
--
-- interactions we know exist but don't need:
--   T2 + H2O <-> HTO + HT: isotopic hydrogen exchange is not modeled
--
-- Physics, verbatim from tg: molar mass 6 g/mol (diatomic T2), cv 10 J/(mol·K)
-- (tg `specific_heat`, gas_types.dm, /datum/gas/tritium; real T2 gas cv is
-- ~20.8 J/(mol*K), NIST-JANAF -- departure listed in docs/RADIATION.md), and
-- `gas_only`. The lightest thing on the station and the one with the least heat
-- in it per mole, which is why a supersaturated fire runs away: the same joules
-- land in a fifth of the heat capacity.
--
-- Decay (NNDC / ENSDF for H-3, ICRP Publication 107):
--   * half-life 12.32 yr = 3.887896e8 s (`lambda = 1.78283e-9 /s`).
--   * diatomic T2 carries TWO tritium nuclei per mole: average beta kinetic
--     energy is 5.682 keV per decay (E_max 18.591 keV), so one mole of T2
--     releases `2 * 5.682e3 * 1.602176634e-19 * N_A = 1.096459e9 J/mol`,
--     giving 1.955 W/mol = 0.326 W/g (matching measured tritium specific heat
--     0.324 W/g).
--   * emissions: `beta = 1.0` (antineutrino energy is already excluded from
--     the 5.682 keV average; He-3 recoil is ~3 eV). Stopped completely by a
--     sealed glass or metal vessel (`docs/RADIATION.md`, single-band beta);
--     its hazard is breathing it in.
--   * products: `helium = 2.0` (`T2 -> 2 He-3`, lumped into `helium`;
--     docs/RADIATION.md, isotope species lumping).
--   * `metabolism_rate = 0`: inhaled moles stay conserved rather than being
--     deleted on the 2 s metabolism clock (docs/RADIATION.md).
--
-- `visible` carries the threshold and NO tint, which is deliberate: a
-- gas the room can see enough of to matter but that nothing has been
-- given a color for is simply not drawn (the stream draws a gas that
-- is both visible and tinted, and nothing else). The day somebody wants
-- to see it, one line here is the whole change.
--
-- It also earns a file because a mapper reaches for it: a stationary
-- tank of it is a placement any map can make, and a chamber authored to
-- hold it is a thing somebody will want to draw.
return {
    id = "tritium",
    name = "tritium",
    molar_mass = 6.0,
    cv = 10.0,
    phase = "gas_only",
    decay = {
        half_life_s = 3.887896e8,
        energy_j_per_mol = 1.096459e9,
        products = { helium = 2.0 },
        emissions = { beta = 1.0 },
    },
    visible = { mol_per_m3 = 0.25, factor = 20 },
    dangerous = true,
    metabolism_rate = 0,
    -- Where this sits in a tool that offers every substance there is
    -- (docs/MAP-PROPERTIES.md, the recipe panel). Under the air a station is
    -- made of, over every substance that only ever lives in a beaker.
    relevance = 40,
    -- tg's `dangerous = TRUE` (gas_types.dm:175).
    group = "poison",
    -- What a placard says about this substance alone
    -- (docs/chemistry/substances.md, `hazard`).
    -- Fictional: hydrogen's fire numbers, and it is the isotope that decays.
    hazard = { health = 2, fire = 4, instability = 1, special = "radioactive" },
}
