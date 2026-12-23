-- What each fuel gas does as it burns: its equation per mole, its heat, its
-- pace and the temperature it lights itself at. Both of a fuel's rules read
-- one record here (reactions/<fuel>_fire.luau with a spark,
-- reactions/autoignition/ without), so they burn alike.
--
-- Energy is the lower heating value from NIST WebBook gas formation
-- enthalpies, positive for exothermic. Water leaves as gas, so its latent
-- heat is the phase step's. Ethanol keeps the pack's own figure.
--
-- Rate is tg's gas-fire shape and its divisor 9 (reactions/plasma_fire.luau),
-- ramped from the coldest gas a spark lights (`ignition.WINDOWS`) to full
-- speed at the autoignition point. Those temperatures are all
-- the US Coast Guard's (CHRIS, 1999) as NOAA CAMEO carries them, so their
-- order means something; other tables differ, most of all for hydrogen.
local ignition = require("@lib/ignition")
local water_energy = require("@lib/matter/water_energy")

local fuel_burns = {}

local DH_F_METHANE = -74.87e3
local DH_F_ETHANE = -84.0e3
local DH_F_HCN = 135.14e3
local DH_F_CO2 = -393.51e3
local DH_F_WATER_GAS = -water_energy.BURN_J_PER_MOL

local GAS_FIRE_DIVISOR = 9.0

-- H2 + 0.5 O2 -> H2O. The divisor is tg's own for hydrogen, 2
-- (`FIRE_HYDROGEN_BURN_RATE_DELTA`, __DEFINES/reactions.dm:67). Lights itself
-- at 1065 F; NFPA has 500 C and the ILO-WHO safety card 560.
fuel_burns.hydrogen = table.freeze({
    fuel = "hydrogen",
    oxygen = 0.5,
    products = { ["water:gas"] = 1.0 },
    -- Shared with what the electrolyzer pays to undo it.
    energy = water_energy.BURN_J_PER_MOL,
    divisor = 2.0,
    window = ignition.WINDOWS.hydrogen_fire,
    autoignition_k = 847,
}) :: ignition.FuelBurn

-- CH4 + 2 O2 -> CO2 + 2 H2O. 1004 F.
fuel_burns.methane = table.freeze({
    fuel = "methane",
    oxygen = 2.0,
    products = { ["co2:gas"] = 1.0, ["water:gas"] = 2.0 },
    energy = DH_F_METHANE - DH_F_CO2 - 2 * DH_F_WATER_GAS,
    divisor = GAS_FIRE_DIVISOR,
    window = ignition.WINDOWS.methane_fire,
    autoignition_k = 813.15,
}) :: ignition.FuelBurn

-- C2H6 + 3.5 O2 -> 2 CO2 + 3 H2O. 940 F.
fuel_burns.ethane = table.freeze({
    fuel = "ethane",
    oxygen = 3.5,
    products = { ["co2:gas"] = 2.0, ["water:gas"] = 3.0 },
    energy = DH_F_ETHANE - 2 * DH_F_CO2 - 3 * DH_F_WATER_GAS,
    divisor = GAS_FIRE_DIVISOR,
    window = ignition.WINDOWS.ethane_fire,
    autoignition_k = 777.59,
}) :: ignition.FuelBurn

-- HCN + 1.25 O2 -> CO2 + 0.5 H2O + 0.5 N2. 1004 F.
fuel_burns.hcn = table.freeze({
    fuel = "hcn",
    oxygen = 1.25,
    products = { ["co2:gas"] = 1.0, ["water:gas"] = 0.5, ["n2:gas"] = 0.5 },
    energy = DH_F_HCN - DH_F_CO2 - 0.5 * DH_F_WATER_GAS,
    divisor = GAS_FIRE_DIVISOR,
    window = ignition.WINDOWS.hcn_fire,
    autoignition_k = 813.15,
}) :: ignition.FuelBurn

-- C2H5OH + 3 O2 -> 2 CO2 + 3 H2O. The energy is pack feel, under a fifth of
-- the real 1.28 MJ. 689 F.
fuel_burns.ethanol = table.freeze({
    fuel = "ethanol",
    oxygen = 3.0,
    products = { ["co2:gas"] = 2.0, ["water:gas"] = 3.0 },
    energy = 2.4e5,
    divisor = GAS_FIRE_DIVISOR,
    window = ignition.WINDOWS.ethanol_fire,
    autoignition_k = 638.15,
}) :: ignition.FuelBurn

return table.freeze(fuel_burns)
