-- Hydrogen hot enough to light with no spark, in a tile, a pipe or a vessel.
--
-- interactions we use:
--   2 H2 + O2 -> 2 H2O (hydrogen_autoignition)
--
-- The numbers are lib/fuel_burns.luau's, the gates lib/ignition.luau's.
local fuel_burns = require("@lib/fuel_burns")
local ignition = require("@lib/ignition")

return ignition.self_lit_rule("hydrogen_autoignition", fuel_burns.hydrogen)
