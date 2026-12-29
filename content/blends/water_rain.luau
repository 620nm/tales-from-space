-- Rainwater: liquid water fallout for temperate rain and storm presets
-- (`weathers/rain.luau`, `weathers/storm.luau`). At 295.15 K (22 C) the
-- drops fall as liquid water and collect on open-sky floors as puddles
-- without evaporative cooling in dry air freezing them back to ice.
--
-- A fallout reads only its rows' proportions and its temperature, and every
-- row must rest condensed at that temperature. `:liquid` says what it is.
-- The amount is liquid water's own density (1.0 g/mL over 18.015 g/mol,
-- `substances/water.luau`) so the file reads as a cubic meter of water; the
-- precipitation slot's `kg_per_m2_s` sets how much falls.
local DENSITY_G_PER_ML = 1.0
local MOLAR_MASS = 18.015

return {
    id = "water_rain",
    name = "Rainwater",
    rows = {
        { "water:liquid", DENSITY_G_PER_ML * 1e6 / MOLAR_MASS },
    },
    temperature_k = 295.15,
    amount = "per_m3",
    usage = "internal",
}
