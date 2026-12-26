-- Lowland air at level -1 and below holds twice the methane of the upper
-- sky at the same total pressure, temperature and toxic HCN partial pressure.
-- Moles per cubic meter follow from each partial pressure by p/RT.
local R = 8.314
local T = 200.0
local TOTAL_PA = 150000.0
local METHANE_PA = 15000.0
local HCN_PA = 200.0

return {
    id = "cryo_low_air",
    name = "Cryo-hydrocarbon low air",
    rows = {
        { "n2", (TOTAL_PA - METHANE_PA - HCN_PA) / (R * T) },
        { "methane:gas", METHANE_PA / (R * T) },
        { "hcn:gas", HCN_PA / (R * T) },
    },
    temperature_k = T,
    amount = "per_m3",
    usage = "internal",
}
