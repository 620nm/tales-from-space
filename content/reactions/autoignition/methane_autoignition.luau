-- Methane hot enough to light with no spark, in a tile, a pipe or a vessel.
--
-- interactions we use:
--   CH4 + 2 O2 -> CO2 + 2 H2O (methane_autoignition)
--
-- The numbers are lib/fuel_burns.luau's, the gates lib/ignition.luau's.
local fuel_burns = require("@lib/fuel_burns")
local ignition = require("@lib/ignition")

return ignition.self_lit_rule("methane_autoignition", fuel_burns.methane)
