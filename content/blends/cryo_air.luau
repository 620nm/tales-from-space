-- At level 0 and above, methane accounts for 5% of the 150 kPa sky.
-- Explicit gas rows keep toxic HCN airborne even though its rest phase
-- at 200 K and one atmosphere is solid (substances/petrochemicals/hcn.luau).
-- Moles per cubic meter follow from each partial pressure by p/RT.
local R = 8.314
local T = 200.0
local TOTAL_PA = 150000.0
local METHANE_PA = 7500.0
local HCN_PA = 200.0

return {
    id = "cryo_air",
    name = "Cryo-hydrocarbon air",
    rows = {
        { "n2", (TOTAL_PA - METHANE_PA - HCN_PA) / (R * T) },
        { "methane:gas", METHANE_PA / (R * T) },
        { "hcn:gas", HCN_PA / (R * T) },
    },
    temperature_k = T,
    amount = "per_m3",
    usage = "internal",
}
