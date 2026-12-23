-- What a mole of water holds as ice, liquid and steam, and what it takes to
-- split one into hydrogen and oxygen. The engine's own ledger, u = cv * T + b
-- (its docs/matter/registry.md), so a machine that charges `split_j_per_mol`
-- agrees with what the matter really gains. Prototype-sandbox safe: no `sim`.
local ignition = require("@lib/ignition")

local water_energy = {}

export type WaterPhase = "solid" | "liquid" | "gas"

-- Heat capacity by phase, J/(mol K). Ice and liquid are the measured figures
-- near 273 K and 298 K. Steam is constant-volume: the 500 K cp of 35.226
-- (NIST-JANAF, H-064) less R. It is 25.3 in a warm room, 27.5 at a turbine's
-- 550 K and 33.0 at 1000 K, so 500 K sits between rooms and fires.
water_energy.CV = table.freeze({ solid = 38.0, liquid = 75.3, gas = 26.9 })

-- Melting and boiling points at one atmosphere, K, and the latent heat at
-- each, J/mol.
water_energy.PHASE = table.freeze({ melt = 273.15, boil = 373.15, l_fus = 6010.0, l_vap = 40660.0 })

-- Gas heat capacities of what water splits into, J/(mol K), for
-- substances/hydrogen.luau and substances/o2.luau, which say where each is from.
water_energy.HYDROGEN_CV = 20.5
water_energy.OXYGEN_CV = 20.0

-- What a mole of hydrogen gives burning to steam, J: the formation enthalpy
-- of water gas (NIST WebBook), and reactions/hydrogen_fire.luau's `energy`.
water_energy.BURN_J_PER_MOL = 241826

local CV, PHASE = water_energy.CV, water_energy.PHASE
-- A mole of hydrogen with its half mole of oxygen.
local GASES_CV = water_energy.HYDROGEN_CV + 0.5 * water_energy.OXYGEN_CV
-- The fire gives the same heat at any temperature, but its gases hold more
-- than the steam they become, so the coldest fire gives the best return.
local COLDEST_FIRE_K = ignition.WINDOWS.hydrogen_fire.lo

-- What a mole of water holds at `temp_k`, J, from ice at absolute zero.
function water_energy.held_j_per_mol(phase: WaterPhase, temp_k: number): number
    if phase == "solid" then
        return CV.solid * temp_k
    end
    local melted_j = CV.solid * PHASE.melt + PHASE.l_fus
    if phase == "liquid" then
        return melted_j + CV.liquid * (temp_k - PHASE.melt)
    end
    return melted_j + CV.liquid * (PHASE.boil - PHASE.melt) + PHASE.l_vap + CV.gas * (temp_k - PHASE.boil)
end

-- What splitting a mole of water at `water_k` into gases at `gas_k` costs, J:
-- the most that burning those gases, at any temperature a fire can have, and
-- bringing the steam back to that same water could return. So no loop gains.
function water_energy.split_j_per_mol(phase: WaterPhase, water_k: number, gas_k: number): number
    return water_energy.BURN_J_PER_MOL
        + water_energy.held_j_per_mol("gas", gas_k)
        - water_energy.held_j_per_mol(phase, water_k)
        + (GASES_CV - CV.gas) * (gas_k - COLDEST_FIRE_K)
end

return water_energy
