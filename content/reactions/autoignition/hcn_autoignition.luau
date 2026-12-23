-- Hydrogen cyanide hot enough to light with no spark, in a tile, a pipe or a vessel.
--
-- interactions we use:
--   4 HCN + 5 O2 -> 4 CO2 + 2 H2O + 2 N2 (hcn_autoignition)
--
-- The numbers are lib/fuel_burns.luau's, the gates lib/ignition.luau's.
local fuel_burns = require("@lib/fuel_burns")
local ignition = require("@lib/ignition")

return ignition.self_lit_rule("hcn_autoignition", fuel_burns.hcn)
