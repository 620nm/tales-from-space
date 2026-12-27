-- Oxygen-poor pyrolysis of liquid tholin slurry.
--
-- interactions we use:
--   C14H29N3(l) -> (CH2)8 + 2 CH4 + 2 HCN + NH3 + 2 C (tholin_slurry_cracking)
--
-- The window cuts off the bell's lower shoulder. The plateau covers the
-- 520–850 K dial plus 75 K of local heating from the carbon bed. As with
-- naphtha, one step cracks up to 4 L and the heater pays for warming it.
-- The oxygen gate reserves oxygenated feed for tholin_slurry_autoignition
-- even while the furnace warms through the gap before it can ignite.
local ignition = require("@lib/ignition")

return {
    id = "tholin_slurry_cracking",
    requires = {
        { blocked = { "o2:gas", ignition.MIN_FUEL_MOL } },
    },
    temp_window = { lo = 520.0, hi = math.huge },
    reactants = { ["tholin_slurry:liquid"] = 1.0 },
    products = {
        ["polymer_resin:solid"] = 1.0,
        ["methane:gas"] = 2.0,
        ["hcn:gas"] = 2.0,
        ["ammonia:gas"] = 1.0,
        ["carbon:solid"] = 2.0,
    },
    energy = 0.0,
    rate = {
        bell = {
            temp_min = 500.0,
            opt_lo = 520.0,
            opt_hi = 925.0,
            temp_max = 1250.0,
            exponent = 2.0,
            base_rate = 4.0,
        },
    },
}
