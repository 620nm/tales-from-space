-- Liquid tholin slurry burning in oxygen without a spark.
--
-- interactions we use:
--   4 C14H29N3(l) + 85 O2(g) -> 56 CO2 + 58 H2O + 6 N2 (tholin_slurry_autoignition)
--
-- Per mole of slurry, assume zero formation enthalpy for the blend and
-- use the CO2 and steam figures from lib/fuel_burns.luau. The fire runs
-- at the gas fires' full pace from the 640 K ignition point. The oxygen
-- minimum matches the spark rules and complements tholin_slurry_cracking.
local ignition = require("@lib/ignition")
local water_energy = require("@lib/matter/water_energy")

local IGNITION_K = 640.0
local CO2_FORMATION_J_PER_MOL = -393.51e3

return {
    id = "tholin_slurry_autoignition",
    priority = "fire",
    requires = {
        { min = { "o2:gas", ignition.MIN_FUEL_MOL } },
        { column_below = { "atmos_resin", ignition.RESIN_FLOOR } },
    },
    temp_window = { lo = IGNITION_K, hi = math.huge },
    reactants = { ["tholin_slurry:liquid"] = 1.0, ["o2:gas"] = 21.25 },
    products = { ["co2:gas"] = 14.0, ["water:gas"] = 14.5, ["n2:gas"] = 1.5 },
    rate = {
        burn = {
            limiting = "tholin_slurry:liquid",
            divisor = 9.0,
            ramp = { floor_k = ignition.IGNITE_K, ceiling_k = IGNITION_K },
        },
    },
    energy = 14.5 * water_energy.BURN_J_PER_MOL - 14 * CO2_FORMATION_J_PER_MOL,
    volatile = true,
}
