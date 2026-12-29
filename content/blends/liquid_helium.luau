-- Liquid helium dewar charge: 900 L of subcooled liquid helium at 3.0 K
-- (90% of a 1,000 L liquid dewar's shell, leaving 100 L of ullage headspace
-- above the 5% minimum headspace floor while sitting in the full gauge band
-- >= 75%).
--
-- Authored as an absolute AMOUNT (`amount = "total"`), following
-- `water_10l.luau`, because a filled dewar dose is a fixed liquid charge
-- derived from helium's liquid density (0.125 g/mL) and molar mass
-- (4.0026 g/mol): 900 L * 125 g/L / 4.0026 g/mol = 28,106.73 mol.
--
-- The row is unsuffixed so it lands in helium's rest phase at 3.0 K and
-- 1 atm: liquid (Psat(3.0 K) = 38.7 kPa < 101.325 kPa). On the first settle
-- ~155 mol flash into the 100 L headspace, settling near 2.97 K and 37.6 kPa
-- (well below the dewar's 1,200 kPa relief valve and 2,500 kPa rating).
local LITERS = 900.0
local ML_PER_L = 1000.0
local DENSITY_G_PER_ML = 0.125
local MOLAR_MASS_G_PER_MOL = 4.0026
local n = LITERS * ML_PER_L * DENSITY_G_PER_ML / MOLAR_MASS_G_PER_MOL

return {
    id = "liquid_helium",
    name = "Liquid helium",
    name_label = "lunatic/tfs:blends.liquid_helium.name",
    rows = {
        { "helium", n },
    },
    temperature_k = 3.0,
    amount = "total",
    usage = "matter",
    category = "supplies",
}
