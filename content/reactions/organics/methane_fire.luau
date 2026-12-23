-- Methane fire: methane burning in oxygen.
--
-- interactions we use:
--   CH4 + 2 O2 -> CO2 + 2 H2O (methane_fire)
--
-- This is the fire a spark lights, on a tile; past 813 K methane lights
-- itself (reactions/autoignition/methane_autoignition.luau).
--
-- In a cold methane sky the fire is inverted: the air is fuel and the
-- oxygen is what leaks out of a habitat, so the flame lives in the
-- plume. The products are hot gas that freezes back out as dry ice and
-- water ice once the cell cools to the sky.
--
-- The window opens at methane's flash point, -188 C = 85.15 K (CRC), so a
-- spark lights a plume at 94 K.
local fuel_burns = require("@lib/fuel_burns")
local ignition = require("@lib/ignition")

return ignition.spark_rule("methane_fire", fuel_burns.methane)
