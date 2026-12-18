-- The low air of the cryo-hydrocarbon world, over its basins and seas
-- (level -1 and below, environments/cryo_hydrocarbon.luau): the same 1.5 bar
-- at 94 K as `cryo_air`, with twice the methane, 15 kPa.
--
-- At 15 kPa methane stays just below its dew line. The loader checks the
-- stratum against the phase curve in
-- `content/substances/petrochemicals/methane.luau`.
--
-- Falling HCN snow limits sight in the basins.
local R = 8.314
local T = 94.0
local TOTAL_PA = 150000.0
local METHANE_PA = 15000.0

return {
    id = "cryo_low_air",
    name = "Cryo-hydrocarbon low air",
    rows = {
        { "n2", (TOTAL_PA - METHANE_PA) / (R * T) },
        { "methane:gas", METHANE_PA / (R * T) },
    },
    temperature_k = T,
    amount = "per_m3",
    usage = "internal",
}
