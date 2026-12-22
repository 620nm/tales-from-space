-- The gas turbine's arithmetic, tg's verbatim: how much gas one stage
-- pumps into the next and the work it does on the way (`transfer_gases`,
-- turbine.dm:142-162), and the shaft speed and grid watts the ejected gas
-- makes (:677-685). Each stage is a section read as a gas holder
-- (`sim.matter_read`); lib/power/gas_turbine_turns.luau sequences the passes.
local progress_lib = require("@lib/power/gas_turbine_progress")

local gas_turbine_stages = {}

export type TransferProgress = { rotor: Handle, run: number, hold_s: number }

-- The gas-only view of a mixture: condensed matter contributes no moles,
-- heat capacity or temperature to the turbine's work.
export type GasRead = {
    pressure_kpa: number,
    temp_k: number,
    volume_l: number,
    moles: number,
    heat_capacity_j_per_k: number,
}

-- The three stages a pass reads, in flow order.
export type Stages = { compressor: GasRead, rotor: GasRead, outlet: GasRead }

-- R_IDEAL_GAS_EQUATION, kPa*L/(K*mol) (code/__DEFINES/atmospherics/atmos_core.dm:23).
local R = 8.31
-- MOLAR_ACCURACY, the QUANTIZE step (atmos_core.dm:50; atmos_mob_interaction.dm:14).
local MOLAR_ACCURACY = 1e-4
-- MINIMUM_TURBINE_PRESSURE, the PRESSURE_MAX floor (turbine.dm:2-4).
local MINIMUM_KPA = 0.01
-- `gas_pressure_calculate` moves nothing under this head (gas_mixture.dm:600).
local MIN_PUMP_DELTA_KPA = 0.01
-- code/__DEFINES/turbine_defines.dm:10-24.
local RPM_CONVERSION = 15
local RECTIFICATION = 0.3
local WORK_CONVERSION = 0.01
local HEAT_CONVERSION = 0.005
local COMPRESSOR_STATOR_INTERACTION = 0.15
-- TCMB, the cosmic background floor, kelvin (atmos_core.dm:27).
local TCMB = 2.7

-- DM's `round(x, step)`: the nearest multiple of `step`.
local function round_to(x: number, step: number): number
    return ((x / step + 0.5) // 1) * step
end
gas_turbine_stages.round_to = round_to

-- A MatterRead as the gas mixture tg's turbine arithmetic expects.
local function gas_read(reading: MatterRead): GasRead
    local moles = 0
    for _, row in reading.contents do
        moles += row.gas or 0
    end
    return {
        pressure_kpa = reading.pressure_kpa,
        temp_k = if moles > 0 then reading.temp_k else 0,
        volume_l = reading.headspace_l,
        moles = moles,
        heat_capacity_j_per_k = reading.gas_heat_capacity_j_per_k,
    }
end
gas_turbine_stages.gas_read = gas_read

-- The three sections' gas, or nil while any of them cannot be read.
function gas_turbine_stages.read(compressor: Handle, rotor: Handle, outlet: Handle): Stages?
    local first, second, third =
        sim.matter_read(compressor), sim.matter_read(rotor), sim.matter_read(outlet)
    if first == nil or second == nil or third == nil then
        return nil
    end
    return {
        compressor = gas_read(first),
        rotor = gas_read(second),
        outlet = gas_read(third),
    }
end

-- `PRESSURE_MAX` of a holder's pressure.
local function floored_kpa(reading: GasRead): number
    local p = reading.pressure_kpa
    return if p > MINIMUM_KPA then p else MINIMUM_KPA
end
gas_turbine_stages.floored_kpa = floored_kpa

-- `gas_pressure_calculate`'s plain form (gas_mixture.dm:584-604): the moles
-- that bring `output` to `target_kpa`. The engine's pumps skip tg's
-- quadratic branch too (its docs/atmos/in-line-machines.md).
local function pump_moles(input: GasRead, output: GasRead, target_kpa: number): number
    if input.moles <= 0 or input.temp_k <= 0 or input.volume_l <= 0 or output.volume_l <= 0 then
        return 0
    end
    local delta = if output.temp_k <= 0 or output.moles <= 0
        then target_kpa
        else target_kpa - output.pressure_kpa
    if delta < MIN_PUMP_DELTA_KPA then
        return 0
    end
    local needed = delta * output.volume_l / (input.temp_k * R)
    return if needed < input.moles then needed else input.moles
end
gas_turbine_stages.pump_moles = pump_moles

-- Yielding between calls keeps same-owner folding from recombining chunks
-- above the engine's 1 MJ cap without spending one task spawn per chunk.
local ENERGY_CHUNK_J = 1e6
local GAS_PHASES: { "gas" | "liquid" | "solid" | "suspended" } = { "gas" }

local function add_energy(owner: Handle, joules: number, progress: TransferProgress?): boolean
    if joules ~= joules or joules == math.huge or joules == -math.huge then
        return true
    end
    local remaining = joules
    while remaining ~= 0 do
        local chunk = if remaining < -ENERGY_CHUNK_J
            then -ENERGY_CHUNK_J
            elseif remaining > ENERGY_CHUNK_J then ENERGY_CHUNK_J
            else remaining
        sim.matter.add_energy({ owner = owner, joules = chunk })
        if progress ~= nil and not progress_lib.touch(progress.rotor, progress.run, progress.hold_s) then
            return false
        end
        remaining -= chunk
        if remaining ~= 0 then
            sim.sleep(sim.seconds(1))
        end
    end
    return true
end

-- `transfer_gases` (turbine.dm:142-162): pump `input` into `output` at
-- `input`'s pressure times `intake`, heat `output` by the work, and answer
-- the work less `remove`, capped by the heat the output holds above TCMB
-- (:157-161). The parcel keeps its source's volume (`remove`,
-- gas_mixture.dm:206). A refused transfer heats nothing and does no work.
function gas_turbine_stages.transfer(
    from: MatterOwner | Handle,
    input: GasRead,
    to: Handle,
    output: GasRead,
    remove: number,
    intake: number,
    progress: TransferProgress?
): number
    local moles = pump_moles(input, output, input.pressure_kpa * intake)
    if moles <= 0 then
        return 0
    end
    local raw_parcel_kpa = moles * R * input.temp_k / input.volume_l
    local parcel_kpa = if raw_parcel_kpa > MINIMUM_KPA then raw_parcel_kpa else MINIMUM_KPA
    local work = round_to(moles, MOLAR_ACCURACY)
        * R
        * input.temp_k
        * math.log((input.volume_l * parcel_kpa) / (output.volume_l * floored_kpa(output)))
        * WORK_CONVERSION
    work -= remove
    local refused = sim.matter.transfer({ from = from, to = to, amount = moles, phases = GAS_PHASES })
    if refused ~= nil then
        return 0
    end
    -- tg reads `output_mix` after the pump (:157-161); a handler's reads do
    -- not see its own writes, so the merge is figured: the parcel carries
    -- its source's gas heat capacity per mole and its temperature. A moved
    -- gas parcel has positive capacity, so the merged capacity is not zero.
    local parcel = input.heat_capacity_j_per_k * moles / input.moles
    local capacity = output.heat_capacity_j_per_k + parcel
    local temp_k = (output.heat_capacity_j_per_k * output.temp_k + parcel * input.temp_k)
        / capacity
    local max_work = (capacity * temp_k - capacity * TCMB) / HEAT_CONVERSION
    if max_work < work then
        work = max_work
    end
    local raw_heated_k = (temp_k * capacity + work * HEAT_CONVERSION) / capacity
    local heated_k = if raw_heated_k > TCMB then raw_heated_k else TCMB
    if not add_energy(to, capacity * (heated_k - temp_k), progress) then
        return 0
    end
    return work
end

-- The ejected gas's work (turbine.dm:677-679): its expansion from the
-- compressor's pressure, less the compressor's share and the outlet's work.
function gas_turbine_stages.ejected_work(
    moles: number,
    outlet: GasRead,
    compressor_kpa: number,
    compressor_work: number,
    turbine_work: number
): number
    local raw_ejected_kpa = moles * R * outlet.temp_k / outlet.volume_l
    local ejected_kpa = if raw_ejected_kpa > MINIMUM_KPA then raw_ejected_kpa else MINIMUM_KPA
    local work = round_to(moles, MOLAR_ACCURACY)
        * R
        * outlet.temp_k
        * math.log(compressor_kpa / ejected_kpa)
    local net = work - compressor_work * COMPRESSOR_STATOR_INTERACTION - turbine_work
    return if net > 0 then net else 0
end

-- The shaft speed `work` makes on the three parts, unrounded and unheld.
local function shaft_rpm(work: number, compressor: number, rotor: number, stator: number): number
    return math.pow(work * compressor, stator) * rotor / RPM_CONVERSION
end

-- The compressor's and the outlet's volumes, litres (turbine.dm:297, :350).
local COMPRESSOR_L = 1000
local OUTLET_L = 6000
local FULL_EXPANSION = math.log(OUTLET_L / COMPRESSOR_L)

-- The shaft speed a compressor filled to `kpa` could make: that gas let out
-- to the outlet's volume, the work `ejected_work` counts before any losses.
-- The gauge's reading (lib/power/turbine_look.luau), never the run's.
function gas_turbine_stages.pressure_rpm(
    kpa: number,
    compressor: number,
    rotor: number,
    stator: number
): number
    if kpa <= 0 then
        return 0
    end
    return shaft_rpm(kpa * COMPRESSOR_L * FULL_EXPANSION, compressor, rotor, stator)
end

-- `rpm` off the work and the three parts' efficiencies, rounded up and
-- held under the parts' rating (turbine.dm:681-682).
function gas_turbine_stages.rpm(
    work: number,
    compressor: number,
    rotor: number,
    stator: number,
    max_rpm: number
): number
    local rpm = math.ceil(shaft_rpm(work, compressor, rotor, stator))
    return if rpm < max_rpm then rpm else max_rpm
end

-- The grid's watts at `rpm`: tg adds `rpm * 0.3 * 15 * seconds_per_tick`
-- joules a pass (turbine.dm:684), so this a second.
function gas_turbine_stages.watts(rpm: number): number
    return rpm * RECTIFICATION * RPM_CONVERSION
end

return gas_turbine_stages
