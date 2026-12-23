-- Hydrogen fire: hydrogen burning in oxygen to steam.
--
-- interactions we use:
--   2 H2 + O2 -> 2 H2O (hydrogen_fire)
--
-- This is the fire a spark lights, on a tile. Below 847 K the
-- electrolyzer's mixed gas is safe until something lights it; from there
-- up it lights itself (reactions/autoignition/hydrogen_autoignition.luau).
--
-- Energy is the lower heating value. The electrolyzer pays for the higher
-- one (lib/matter/water_energy.luau), and the difference is the latent heat
-- the steam gives back as it condenses. tg's 2.8 MJ/mol is not ported.
--
-- Rate: 4.5 times methane's at full ramp, as tg's own divisors have it: a
-- real hydrogen flame is several times as fast as methane's. No flash point
-- is on record, because hydrogen is a gas from 20.28 K, its boiling point
-- (PubChem, -252.87 C), so any of it can be lit.
local fuel_burns = require("@lib/fuel_burns")
local ignition = require("@lib/ignition")

return ignition.spark_rule("hydrogen_fire", fuel_burns.hydrogen)
