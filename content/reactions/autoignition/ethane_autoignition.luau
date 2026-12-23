-- Ethane hot enough to light with no spark, in a tile, a pipe or a vessel.
--
-- interactions we use:
--   2 C2H6 + 7 O2 -> 4 CO2 + 6 H2O (ethane_autoignition)
--
-- The numbers are lib/fuel_burns.luau's, the gates lib/ignition.luau's.
local fuel_burns = require("@lib/fuel_burns")
local ignition = require("@lib/ignition")

return ignition.self_lit_rule("ethane_autoignition", fuel_burns.ethane)
