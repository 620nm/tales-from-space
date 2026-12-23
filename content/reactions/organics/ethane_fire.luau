-- Ethane fire: ethane burning in oxygen.
--
-- interactions we use:
--   2 C2H6 + 7 O2 -> 4 CO2 + 6 H2O (ethane_fire)
--
-- This is the fire a spark lights, on a tile; past 745 K ethane lights
-- itself (reactions/autoignition/ethane_autoignition.luau).
--
-- At 94 K ethane is a liquid with almost no vapor over it, so a cold sea's
-- ethane burns only once something else (its methane,
-- reactions/organics/methane_fire.luau) has warmed the cell past ethane's
-- flash point, -135 C = 138.15 K (CRC), where the window opens.
local fuel_burns = require("@lib/fuel_burns")
local ignition = require("@lib/ignition")

return ignition.spark_rule("ethane_fire", fuel_burns.ethane)
