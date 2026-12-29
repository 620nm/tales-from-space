-- Snow: solid water fallout for cold-weather snowfall (`weathers/snow.luau`).
-- At 263.15 K (-10 C) the flakes fall as ice crystals, drift under wind, and
-- melt indoors or when the sky warms past freezing.
--
-- A fallout reads only its rows' proportions and its temperature, and every
-- row must rest condensed at that temperature. `:solid` says what it is.
-- The amount is ice's own density (0.917 g/mL over 18.015 g/mol,
-- `substances/water.luau`) so the file reads as a cubic meter of solid ice;
-- the precipitation slot's `kg_per_m2_s` sets how much falls.
local DENSITY_G_PER_ML = 0.917
local MOLAR_MASS = 18.015

return {
    id = "water_snow",
    name = "Snow",
    rows = {
        { "water:solid", DENSITY_G_PER_ML * 1e6 / MOLAR_MASS },
    },
    temperature_k = 263.15,
    amount = "per_m3",
    usage = "internal",
}
