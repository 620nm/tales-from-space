-- Ethanol vapor hot enough to light with no spark, in a tile, a pipe or a vessel.
--
-- interactions we use:
--   C2H5OH + 3 O2 -> 2 CO2 + 3 H2O (ethanol_autoignition)
--
-- The numbers are lib/fuel_burns.luau's, the gates lib/ignition.luau's.
--
-- The spark's own rule stops at 312 K (reactions/ethanol_fire.luau), so
-- between there and here ethanol vapor does not burn at all.
local fuel_burns = require("@lib/fuel_burns")
local ignition = require("@lib/ignition")

return ignition.self_lit_rule("ethanol_autoignition", fuel_burns.ethanol)
