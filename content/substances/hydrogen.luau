-- Hydrogen: H2, the molecule.
--
-- interactions we use:
--   2 H2 + O2 -> 2 H2O (hydrogen_fire)
-- interactions we know exist but don't need:
--   H2 + F2 -> 2 HF: violent with no spark in reality; no HF substance,
--     so fluorine and hydrogen are inert together
--   H2 + Cl2 -> 2 HCl: needs light or a spark, and the pack has no HCl
--   hydrogen lighting by itself over 847 K, or failing to burn outside its
--     4-75 % flammability limits: every fire here waits for the ignition
--     latch, and a reaction has no mixture-fraction gate
--
-- ONE ID PER MOLECULE. tg's `hydrogen` REAGENT is a single atom -- its
-- ammonia recipe takes 3 parts hydrogen to 1 nitrogen, which is H3N
-- and not 3 H2 + N2 -- and its `/datum/gas/hydrogen` is the diatomic
-- gas the atmos column knows. Those were one fiction and one fact
-- wearing the same word; this file is the fact, and the recipe that
-- stood on the fiction was rewritten to the molecule's own ratio
-- (reactions/ammonia.luau: 1.5 H2 to 0.5 N2).
--
-- Physics is measured: molar mass 2.016 g/mol (NIST WebBook, C1333740),
-- and gas cv 20.5 J/(mol·K), the 298.15 K cp of 28.836 (NIST-JANAF,
-- H-050) less R. That departs from tg's `specific_heat = 15`, too low for
-- any two-atom gas at room temperature. `dangerous = TRUE` is tg's
-- (gas_types.dm:229-232).
--
-- `gas_only`: hydrogen boils at 20.28 K and nothing condenses it over its
-- critical point, 33.19 K. The coldest machine here reaches 73.15 K, so a
-- curve would be one nothing can reach, and it has no liquid density or
-- flow to state.
--
-- WHERE A CHEMIST GETS IT: not from the dispenser. A permanent gas
-- comes off a canister through a connector port into a vessel with a
-- lid on it (D19), because a press over an open beaker would leave
-- through the mouth it came in by.
-- tg: /datum/gas/hydrogen (gas_types.dm:229), /datum/reagent/hydrogen
-- (other_reagents.dm:1028).
local water_energy = require("@lib/matter/water_energy")

return {
    id = "hydrogen",
    name = "hydrogen",
    molar_mass = 2.016,
    cv = water_energy.HYDROGEN_CV,
    phase = "gas_only",
    dangerous = true,
    -- Colorless in reality; what a panel tints it with (tg: other_reagents.dm:1031 (COLOR_GRAY)).
    color = "#808080",
    -- Where this sits in a tool that offers every substance there is
    -- (docs/MAP-PROPERTIES.md, the recipe panel). Reachable as room air, and
    -- rarely what a room is commissioned holding.
    relevance = 30,
    -- tg's `dangerous = TRUE` (gas_types.dm:233) -- a gas at every station
    -- temperature, so the flag decides between the two gas groups and it
    -- says poison.
    group = "poison",
    -- What a placard says about this substance alone
    -- (docs/chemistry/substances.md, `hazard`).
    -- NFPA 704 for hydrogen. No threshold and no symbol: 4 % of a
    -- room is already flammable, so the 4 has to say so at any
    -- fraction, and an asphyxiant symbol would only be true past the
    -- point where the fire rating had stopped mattering.
    hazard = { health = 0, fire = 4, instability = 0 },
}
