-- Hydrogen fire: hydrogen burning in oxygen to steam.
--
-- interactions we use:
--   2 H2 + O2 -> 2 H2O (hydrogen_fire)
--
-- Written per mole of hydrogen: H2 + 0.5 O2 -> H2O. It needs a spark like
-- every fire here, so an electrolyzer's mixed gas is safe until something
-- lights it. Only a tile takes the `alight` latch: no pipe or vessel is lit.
--
-- Energy: the lower heating value from the NIST WebBook formation enthalpy
-- of water gas, -241.826 kJ/mol; both reactants are elements, at zero. The
-- 285.83 kJ/mol the electrolyzer spends is the higher heating value, and
-- the difference is the latent heat the steam gives back as it condenses.
--
-- Rate: tg's gas-fire shape with tg's own hydrogen divisor, 2
-- (`FIRE_HYDROGEN_BURN_RATE_DELTA`, __DEFINES/reactions.dm:67) against 9
-- for plasma and methane, so 4.5 times methane's rate at full ramp: a real
-- hydrogen flame is several times as fast as methane's. tg's 2.8 MJ/mol
-- is not ported.
--
-- Ramp: no flash point is on record, because hydrogen is a gas from
-- 20.28 K, its boiling point (PubChem, -252.87 C), so any of it can be lit.
-- Full speed is at the autoignition point, 1065 F = 847 K (NOAA
-- CAMEO; other tables run from 500 to 585 C).
local ignition = require("@lib/ignition")

local DH_F_WATER_GAS = -241.826e3
local WINDOW = ignition.WINDOWS.hydrogen_fire
local AUTOIGNITION_K = 847

return {
    id = "hydrogen_fire",
    priority = "fire",
    requires = {
        { min = { "hydrogen:gas", 0.01 } },
        { min = { "o2:gas", 0.01 } },
        { column = { "alight", 0.5 } },
        { column_below = { "atmos_resin", 0.1 } },
    },
    temp_window = WINDOW,
    reactants = { ["hydrogen:gas"] = 1.0, ["o2:gas"] = 0.5 },
    products = { ["water:gas"] = 1.0 },
    rate = {
        burn = {
            limiting = "hydrogen:gas",
            divisor = 2.0,
            ramp = { floor_k = WINDOW.lo, ceiling_k = AUTOIGNITION_K },
        },
    },
    energy = -DH_F_WATER_GAS,
}
