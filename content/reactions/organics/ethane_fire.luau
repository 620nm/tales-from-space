-- Ethane fire: ethane burning in oxygen.
--
-- interactions we use:
--   2 C2H6 + 7 O2 -> 4 CO2 + 6 H2O (ethane_fire)
--
-- This is the fire a spark lights, on a tile; past 778 K ethane lights
-- itself (reactions/autoignition/ethane_autoignition.luau).
--
-- The window opens at ethane's flash point, -135 C = 138.15 K (CRC).
local fuel_burns = require("@lib/fuel_burns")
local ignition = require("@lib/ignition")

return ignition.spark_rule("ethane_fire", fuel_burns.ethane)
