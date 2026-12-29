-- Pressurized helium supply bottle charge: pure helium gas at room
-- temperature and 45 atmospheres (half of a portable canister's 90 atm
-- rating, matching `canister_air.luau`).
--
-- Authored as moles PER CUBIC METER (`amount = "per_m3"`), because gas
-- fill pressure is a density: 1,870.81 mol/m3 puts 3,741.6 mol into a
-- 2,000 L canister at 4,559.6 kPa and 293.15 K.
local R = 8.314
local ONE_ATMOSPHERE_PA = 101325.0
local T = 293.15
local FILL_ATM = 45.0
local n = ONE_ATMOSPHERE_PA * FILL_ATM / (R * T)

return {
    id = "helium_gas",
    name = "Helium gas",
    name_label = "lunatic/tfs:blends.helium_gas.name",
    rows = {
        { "helium", n },
    },
    temperature_k = T,
    amount = "per_m3",
    usage = "matter",
    category = "supplies",
}
