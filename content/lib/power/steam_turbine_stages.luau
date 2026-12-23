-- Pure Rankine steam turbine thermodynamics and matter readings.
--
-- Unlike tg's gas turbine (which awards work for any high-pressure gas
-- expansion), the steam turbine converts only superheated or saturated water
-- vapor (`water:gas` above 373.15 K) expanding from a hot intake into a cooler,
-- lower-pressure exhaust condenser. Non-condensable gases (N2, O2) contribute
-- zero work and raise condenser back-pressure, penalizing the expansion ratio.
-- Extracted electrical work is strictly subtracted from the exhaust steam's
-- thermal energy so First and Second Law conservation hold unconditionally.
local water_energy = require("@lib/matter/water_energy")
local progress_lib = require("@lib/power/turbine_progress")

local steam_turbine_stages = {}

export type TransferProgress = { rotor: Handle, run: number, hold_s: number }

export type SteamRead = {
    pressure_kpa: number,
    temp_k: number,
    volume_l: number,
    gas_moles: number,
    steam_moles: number,
    liquid_moles: number,
}

export type SteamWork = {
    extracted_j: number,
    power_w: number,
    rpm: number,
}

-- Ideal gas constant, kPa*L/(K*mol).
local R = 8.314462618
local STEAM_BOIL_K = water_energy.PHASE.boil
local WATER_FREEZE_K = water_energy.PHASE.melt
local WATER_SAFE_MIN_K = 280.0
local WATER_CV_GAS = water_energy.CV.gas
local WATER_L_VAP = water_energy.PHASE.l_vap
-- Minimum pressure head to drive flow or extract work.
local MIN_DELTA_KPA = 0.01
local MIN_PRESSURE_RATIO = 1.02
-- Reference expansion ratio (10:1) for full expansion efficiency.
local FULL_PR_LOG = math.log(10.0)
-- Carnot efficiency ceiling (real steam turbines top out below 72%).
local MAX_CARNOT = 0.72
-- Maximum fraction of latent enthalpy extractable in one pass without
-- over-cooling below safe condensate temperature.
local MAX_LATENT_EXTRACT = 0.80
-- Shaft speed scaling: 25 W per RPM (40 kW -> 1600 RPM, 1.25 MW -> 50k RPM).
local WATTS_PER_RPM = 25.0
-- Vacuum exhaust fallback sink temperature when condenser tile is empty.
local VACUUM_SINK_K = 293.15
-- Engine per-call energy delta cap.
local ENERGY_CHUNK_J = 1e6

-- Extract gas, steam (`water:gas`), and liquid totals from a MatterRead.
function steam_turbine_stages.read_matter(reading: MatterRead): SteamRead
    local gas_moles = 0
    local steam_moles = 0
    local liquid_moles = 0
    for key, row in reading.contents do
        local g = row.gas or 0
        local l = row.liquid or 0
        gas_moles += g
        liquid_moles += l
        if key == "water" then
            steam_moles += g
        end
    end
    return {
        pressure_kpa = reading.pressure_kpa,
        temp_k = if (gas_moles + liquid_moles) > 0 then reading.temp_k else 0,
        volume_l = reading.headspace_l,
        gas_moles = gas_moles,
        steam_moles = steam_moles,
        liquid_moles = liquid_moles,
    }
end

-- Pressure-driven gas admission across the governor throttle (`intake` in 0.01..1).
-- Only admits gas downhill from `intake_kpa` toward `exhaust_kpa`.
function steam_turbine_stages.admit_moles(
    inlet: SteamRead,
    exhaust_kpa: number,
    intake: number
): number
    if inlet.gas_moles <= 0 or inlet.temp_k <= 0 or inlet.volume_l <= 0 then
        return 0
    end
    local delta_kpa = inlet.pressure_kpa - (if exhaust_kpa > 0 then exhaust_kpa else 0)
    if delta_kpa < MIN_DELTA_KPA then
        return 0
    end
    local raw_drive = delta_kpa * 1000.0 / (R * inlet.temp_k)
    local cap = inlet.gas_moles * 0.85
    local drive = if raw_drive < cap then raw_drive else cap
    local throttle = if intake < 0.01 then 0.01 elseif intake > 1.0 then 1.0 else intake
    local admitted = drive * throttle
    return if admitted > 0 then admitted else 0
end

-- Compute Rankine electrical work, power, and shaft RPM from `steam_moles`
-- expanding from (`inlet_kpa`, `inlet_k`) into (`exhaust_kpa`, `exhaust_k`)
-- over `pass_seconds` seconds with the installed section part efficiencies.
function steam_turbine_stages.rankine_work(
    steam_moles: number,
    inlet_kpa: number,
    inlet_k: number,
    exhaust_kpa: number,
    exhaust_k: number,
    eff_inlet: number,
    eff_core: number,
    eff_exhaust: number,
    max_rpm: number,
    pass_seconds: number
): SteamWork
    if steam_moles <= 0 or inlet_k < STEAM_BOIL_K - 0.1 or pass_seconds <= 0 then
        return { extracted_j = 0, power_w = 0, rpm = 0 }
    end
    local p_out = if exhaust_kpa > 1.0 then exhaust_kpa else 1.0
    local pr = inlet_kpa / p_out
    if pr <= MIN_PRESSURE_RATIO then
        return { extracted_j = 0, power_w = 0, rpm = 0 }
    end
    local t_sink = if exhaust_k > 0
        then (if exhaust_k > WATER_FREEZE_K then exhaust_k else WATER_FREEZE_K)
        else VACUUM_SINK_K
    if inlet_k <= t_sink then
        return { extracted_j = 0, power_w = 0, rpm = 0 }
    end

    local raw_carnot = 1.0 - t_sink / inlet_k
    local eta_carnot = if raw_carnot < 0.0 then 0.0 elseif raw_carnot > MAX_CARNOT then MAX_CARNOT else raw_carnot
    local raw_pressure = math.log(pr) / FULL_PR_LOG
    local eta_pressure = if raw_pressure < 0.0 then 0.0 elseif raw_pressure > 1.0 then 1.0 else raw_pressure
    local raw_parts = (eff_inlet + eff_core) * 0.5 * eff_exhaust
    local eta_parts = if raw_parts < 0.1 then 0.1 elseif raw_parts > 0.90 then 0.90 else raw_parts

    local sensible_j = steam_moles * WATER_CV_GAS * (inlet_k - t_sink)
    local latent_j = steam_moles * WATER_L_VAP
    local work_j = (sensible_j + latent_j) * eta_carnot * eta_pressure * eta_parts

    local safe_dt = inlet_k - WATER_SAFE_MIN_K
    local max_cool_j = steam_moles
        * (WATER_CV_GAS * (if safe_dt > 0 then safe_dt else 0) + WATER_L_VAP * MAX_LATENT_EXTRACT)
    local extracted_j = if work_j < max_cool_j then work_j else max_cool_j
    if extracted_j <= 0 or extracted_j ~= extracted_j then
        return { extracted_j = 0, power_w = 0, rpm = 0 }
    end
    local power_w = extracted_j / pass_seconds
    local raw_rpm = power_w / WATTS_PER_RPM
    local rpm = if raw_rpm < max_rpm then raw_rpm else max_rpm
    return {
        extracted_j = extracted_j,
        power_w = power_w,
        rpm = rpm,
    }
end

-- The shaft speed `kpa` of steam at its boiling point could make in one pass,
-- let out to a vacuum. The gauge's reading (lib/power/turbine_look.luau),
-- never the run's.
function steam_turbine_stages.pressure_rpm(
    kpa: number,
    eff_inlet: number,
    eff_core: number,
    eff_exhaust: number,
    pass_seconds: number
): number
    if kpa <= 0 then
        return 0
    end
    local moles = kpa * 1000.0 / (R * STEAM_BOIL_K)
    return steam_turbine_stages.rankine_work(
        moles,
        kpa,
        STEAM_BOIL_K,
        0,
        0,
        eff_inlet,
        eff_core,
        eff_exhaust,
        math.huge,
        pass_seconds
    ).rpm
end

-- Apply signed thermal energy change to `owner` in <=1 MJ chunks, keeping the
-- expected run's progress lease alive between yields. Returns total applied J.
function steam_turbine_stages.add_energy(
    owner: MatterOwner | Handle,
    joules: number,
    progress: TransferProgress?
): number
    if joules == 0 or joules ~= joules or joules == math.huge or joules == -math.huge then
        return 0
    end
    local remaining = joules
    local applied = 0
    while remaining ~= 0 do
        local chunk = if remaining < -ENERGY_CHUNK_J
            then -ENERGY_CHUNK_J
            elseif remaining > ENERGY_CHUNK_J then ENERGY_CHUNK_J
            else remaining
        local refused = sim.matter.add_energy({ owner = owner, joules = chunk })
        if refused ~= nil then
            return applied
        end
        applied += chunk
        if progress ~= nil and not progress_lib.touch(progress.rotor, progress.run, progress.hold_s) then
            return applied
        end
        remaining -= chunk
        if remaining ~= 0 then
            sim.sleep(sim.seconds(1))
        end
    end
    return applied
end

return steam_turbine_stages
