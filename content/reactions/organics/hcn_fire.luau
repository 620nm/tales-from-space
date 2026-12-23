-- HCN fire: hydrogen cyanide burning in oxygen.
--
-- interactions we use:
--   4 HCN + 5 O2 -> 4 CO2 + 2 H2O + 2 N2 (hcn_fire)
--
-- This is the fire a spark lights, on a tile; past 813 K the gas lights
-- itself (reactions/autoignition/hcn_autoignition.luau). Frost tracked
-- indoors warms, boils off as poison gas, and a spark burns that gas away.
--
-- The -671 kJ often quoted for its heat is the higher heating value, with
-- the water liquid; this is the lower. The window opens at the flash point,
-- -18 C = 255.15 K (CRC).
local fuel_burns = require("@lib/fuel_burns")
local ignition = require("@lib/ignition")

return ignition.spark_rule("hcn_fire", fuel_burns.hcn)
