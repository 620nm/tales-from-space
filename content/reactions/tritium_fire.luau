-- Tritium fire: diatomic tritium burning in oxygen to radioactive tritiated
-- water (`2 T2 + O2 -> 2 T2O`).
--
-- interactions we use:
--   2 T2 + O2 -> 2 T2O (tritium_fire)
--
-- Temperature floor and burn divisor follow tg (`TRITIUM_MINIMUM_BURN_TEMPERATURE
-- = 373.15 K`, `FIRE_TRITIUM_BURN_RATE_DELTA = 2`, `__DEFINES/reactions.dm:71-81`,
-- `reactions.dm:357`), with the ramp ceiling matching pack `fuel_burns.hydrogen`
-- (`847.0 K`). Energy uses pack hydrogen lower heating value
-- (`water_energy.BURN_J_PER_MOL = 241826 J/mol`, `content/lib/fuel_burns.luau`)
-- rather than tg's `2.8e6 J/mol` (`docs/RADIATION.md`).
--
-- Because `tritiated_water` declares `decay` (`content/substances/radioactive/tritiated_water.luau`),
-- both hot vapor and condensed puddles remain physically radioactive (`1.955 W/mol`
-- pure beta, `t_1/2 = 12.32 yr`). Prompt combustion gamma is pulsed proportionally
-- to moles burned by `content/lib/radiation/fire_emit.luau`.
local water_energy = require("@lib/matter/water_energy")

return {
    id = "tritium_fire",
    priority = "fire",
    requires = {
        { min = { "tritium:gas", 0.01 } },
        { min = { "o2:gas", 0.01 } },
        { column_below = { "atmos_resin", 0.1 } },
    },
    temp_window = { lo = 373.15, hi = math.huge },
    reactants = { ["tritium:gas"] = 1.0, ["o2:gas"] = 0.5 },
    products = { ["tritiated_water:gas"] = 1.0 },
    rate = {
        burn = {
            limiting = "tritium:gas",
            divisor = 2.0,
            ramp = { floor_k = 373.15, ceiling_k = 847.0 },
        },
    },
    energy = water_energy.BURN_J_PER_MOL,
    volatile = true,
}
