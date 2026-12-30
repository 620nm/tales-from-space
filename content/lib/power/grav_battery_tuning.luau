-- Gravity battery cryogenic tuning and pure thermal/superconductivity math:
-- helium vessel sizing, temperature-dependent capacity curve, self-discharge
-- heat load, relief valve, leak thresholds, radio alarm bands, and quench
-- sizing constants shared by the cryogenic loop and quench sequence.
local grav_battery_tuning = {}

export type LeakThreshold = {
    read id: string,
    read remaining: number,
    read rate_l_s: number,
}

export type AlarmBand = {
    read band: number,
    read below_margin: number,
    read cooldown_s: number,
    read key: string,
}

export type QuenchRadii = {
    devastation: number,
    heavy: number,
    light: number,
}

-- Helium-4 thermophysical figures mirror `content/substances/helium.luau`
-- (NIST Chemistry WebBook C7440597): 4.0026 g/mol, 0.125 g/mL liquid density,
-- 18.0 J/(mol·K) liquid Cv, 83 J/mol latent heat of vaporization at 4.22 K.
local HELIUM_MOLAR_MASS_G = 4.0026
local HELIUM_LIQUID_DENSITY_G_L = 125.0
local HELIUM_MOL_PER_L = HELIUM_LIQUID_DENSITY_G_L / HELIUM_MOLAR_MASS_G
local HELIUM_LIQUID_CV_J_MOL_K = 18.0
local HELIUM_LVAP_J_MOL = 83.0
local BOIL_J_PER_L = HELIUM_MOL_PER_L * HELIUM_LVAP_J_MOL
local HELIUM_LIQUID_CV_J_L_K = HELIUM_MOL_PER_L * HELIUM_LIQUID_CV_J_MOL_K

local HELIUM_REF_K = 2.7
local HELIUM_BOIL_K = 4.22
local HELIUM_TC_K = 9.2
local MAX_CAPACITY_J = 50_000_000.0
local MIN_CAPACITY_J = 1_000_000.0
local REF_FACTOR = 1.0 - (HELIUM_REF_K / HELIUM_TC_K) * (HELIUM_REF_K / HELIUM_TC_K)

local LEAK_THRESHOLDS: { LeakThreshold } = table.freeze({
    table.freeze({ id = "helium_leak_minor", remaining = 0.75, rate_l_s = 1.5 }),
    table.freeze({ id = "helium_leak_moderate", remaining = 0.50, rate_l_s = 4.0 }),
    table.freeze({ id = "helium_leak_major", remaining = 0.25, rate_l_s = 10.0 }),
})

-- Escalating margin bands on the engineering channel (most severe checked first).
local ALARM_BANDS: { AlarmBand } = table.freeze({
    table.freeze({
        band = 3,
        below_margin = 0.06,
        cooldown_s = 6.0,
        key = "lunatic/tfs:lib.grav_smes_run.alarm_critical",
    }),
    table.freeze({
        band = 2,
        below_margin = 0.18,
        cooldown_s = 15.0,
        key = "lunatic/tfs:lib.grav_smes_run.alarm_warning",
    }),
    table.freeze({
        band = 1,
        below_margin = 0.35,
        cooldown_s = 30.0,
        key = "lunatic/tfs:lib.grav_smes_run.alarm_caution",
    }),
})

local QUENCH_RING_RATIO: { number } = table.freeze({ 18, 37, 39 })
local VESSEL_PORT_CELLS: { number } = table.freeze({ 1, 5, 7, 3 })

-- All gravity battery cryostat, heating, leak, alarm, and quench numbers in
-- one frozen table so retuning never hunts across files.
local VALUES = table.freeze({
    -- Helium vessel and substance constants.
    HELIUM_SUBSTANCE = "helium",
    HELIUM_CAPACITY_L = 1000.0,
    VESSEL_RATED_KPA = 2500.0,
    VESSEL_PORT_VOLUME_L = 200,
    VESSEL_PORT_CELLS = VESSEL_PORT_CELLS,
    VESSEL_VENT_CELL = 1,
    HELIUM_MOLAR_MASS_G = HELIUM_MOLAR_MASS_G,
    HELIUM_LIQUID_DENSITY_G_L = HELIUM_LIQUID_DENSITY_G_L,
    HELIUM_MOL_PER_L = HELIUM_MOL_PER_L,
    HELIUM_LIQUID_CV_J_MOL_K = HELIUM_LIQUID_CV_J_MOL_K,
    HELIUM_LVAP_J_MOL = HELIUM_LVAP_J_MOL,
    BOIL_J_PER_L = BOIL_J_PER_L,
    HELIUM_LIQUID_CV_J_L_K = HELIUM_LIQUID_CV_J_L_K,
    HELIUM_MIN_MOLES = 1.0,

    -- Superconductivity capacity curve and temperatures.
    HELIUM_REF_K = HELIUM_REF_K,
    HELIUM_BOIL_K = HELIUM_BOIL_K,
    HELIUM_TC_K = HELIUM_TC_K,
    MAX_CAPACITY_J = MAX_CAPACITY_J,
    MIN_CAPACITY_J = MIN_CAPACITY_J,
    INITIAL_CHARGE_FRACTION = MIN_CAPACITY_J / MAX_CAPACITY_J,
    CAPACITY_SYNC_EPSILON_J = 1000.0,

    -- Heat load and slow task cadence (never a per-tick handler).
    BASE_HEAT_W = 100.0,
    PER_MJ_HEAT_W = 60.0,
    HEATING_INTERVAL_SECONDS = 2.0,
    -- tg gravitygenerator.dm:120 active draw: 3,000 W while field runs.
    SELF_DRAW_W = 3000.0,

    -- Relief valve boil-off venting.
    RELIEF_TEMP_K = HELIUM_BOIL_K,
    RELIEF_KPA = 1200.0,
    RELIEF_VENT_SHARE = 0.08,
    RELIEF_MIN_GAS_MOLES = 50.0,
    COOL_HYSTERESIS_K = 0.1,

    -- Structural response and damage-induced helium leaks.
    STRUCTURAL_CAPACITY = 200.0,
    STRUCTURAL_ABSORB = 8.0,
    LEAK_THRESHOLDS = LEAK_THRESHOLDS,
    PRESSURE_LEAK_RATE_L_S = 6.0,
    LEAK_MAX_RATE_L_S = 15.0,
    LEAK_AMBIENT_HEAT_W_PER_L_S = 1500.0,
    AMBIENT_TEMP_K = 293.15,

    -- Escalating engineering radio alarms.
    ALARM_BANDS = ALARM_BANDS,
    ALARM_TEMP_MARGIN_K = 0.05,
    ALARM_SOUND = "engine_alert1",
    LEAK_SOUND = "spray",
    OVERTEMP_BAND = 2,

    -- Quench sequence and dry Tesla arc constants shared with `grav_quench.luau`.
    QUENCH_WARNING_SECONDS = 8.0,
    QUENCH_BASE_RADIUS = 39.0,
    QUENCH_RING_RATIO = QUENCH_RING_RATIO,
    QUENCH_REF_L = 1000.0,
    MIN_QUENCH_BOIL_L = 0.5,
    ARC_INTERVAL_SECONDS = 1.5,
    ARC_PACKET_J = 2_500_000.0,
    ARC_MIN_PACKET_J = 250_000.0,
    ARC_RANGE = 7,
    ARC_CUTOFF_J = 100_000.0,
})

grav_battery_tuning.VALUES = VALUES
grav_battery_tuning.HELIUM_SUBSTANCE = VALUES.HELIUM_SUBSTANCE
grav_battery_tuning.HELIUM_CAPACITY_L = VALUES.HELIUM_CAPACITY_L
grav_battery_tuning.VESSEL_RATED_KPA = VALUES.VESSEL_RATED_KPA
grav_battery_tuning.VESSEL_PORT_VOLUME_L = VALUES.VESSEL_PORT_VOLUME_L
grav_battery_tuning.VESSEL_PORT_CELLS = VALUES.VESSEL_PORT_CELLS
grav_battery_tuning.VESSEL_VENT_CELL = VALUES.VESSEL_VENT_CELL
grav_battery_tuning.HELIUM_MOL_PER_L = VALUES.HELIUM_MOL_PER_L
grav_battery_tuning.BOIL_J_PER_L = VALUES.BOIL_J_PER_L
grav_battery_tuning.HELIUM_LIQUID_CV_J_L_K = VALUES.HELIUM_LIQUID_CV_J_L_K
grav_battery_tuning.HELIUM_MIN_MOLES = VALUES.HELIUM_MIN_MOLES
grav_battery_tuning.HELIUM_REF_K = VALUES.HELIUM_REF_K
grav_battery_tuning.HELIUM_BOIL_K = VALUES.HELIUM_BOIL_K
grav_battery_tuning.HELIUM_TC_K = VALUES.HELIUM_TC_K
grav_battery_tuning.MAX_CAPACITY_J = VALUES.MAX_CAPACITY_J
grav_battery_tuning.MIN_CAPACITY_J = VALUES.MIN_CAPACITY_J
grav_battery_tuning.INITIAL_CHARGE_FRACTION = VALUES.INITIAL_CHARGE_FRACTION
grav_battery_tuning.CAPACITY_SYNC_EPSILON_J = VALUES.CAPACITY_SYNC_EPSILON_J
grav_battery_tuning.BASE_HEAT_W = VALUES.BASE_HEAT_W
grav_battery_tuning.PER_MJ_HEAT_W = VALUES.PER_MJ_HEAT_W
grav_battery_tuning.HEATING_INTERVAL_SECONDS = VALUES.HEATING_INTERVAL_SECONDS
grav_battery_tuning.SELF_DRAW_W = VALUES.SELF_DRAW_W
grav_battery_tuning.RELIEF_TEMP_K = VALUES.RELIEF_TEMP_K
grav_battery_tuning.RELIEF_KPA = VALUES.RELIEF_KPA
grav_battery_tuning.RELIEF_VENT_SHARE = VALUES.RELIEF_VENT_SHARE
grav_battery_tuning.RELIEF_MIN_GAS_MOLES = VALUES.RELIEF_MIN_GAS_MOLES
grav_battery_tuning.COOL_HYSTERESIS_K = VALUES.COOL_HYSTERESIS_K
grav_battery_tuning.STRUCTURAL_CAPACITY = VALUES.STRUCTURAL_CAPACITY
grav_battery_tuning.STRUCTURAL_ABSORB = VALUES.STRUCTURAL_ABSORB
grav_battery_tuning.LEAK_THRESHOLDS = VALUES.LEAK_THRESHOLDS
grav_battery_tuning.PRESSURE_LEAK_RATE_L_S = VALUES.PRESSURE_LEAK_RATE_L_S
grav_battery_tuning.LEAK_MAX_RATE_L_S = VALUES.LEAK_MAX_RATE_L_S
grav_battery_tuning.LEAK_AMBIENT_HEAT_W_PER_L_S = VALUES.LEAK_AMBIENT_HEAT_W_PER_L_S
grav_battery_tuning.AMBIENT_TEMP_K = VALUES.AMBIENT_TEMP_K
grav_battery_tuning.ALARM_BANDS = VALUES.ALARM_BANDS
grav_battery_tuning.ALARM_TEMP_MARGIN_K = VALUES.ALARM_TEMP_MARGIN_K
grav_battery_tuning.ALARM_SOUND = VALUES.ALARM_SOUND
grav_battery_tuning.LEAK_SOUND = VALUES.LEAK_SOUND
grav_battery_tuning.OVERTEMP_BAND = VALUES.OVERTEMP_BAND
grav_battery_tuning.QUENCH_WARNING_SECONDS = VALUES.QUENCH_WARNING_SECONDS
grav_battery_tuning.QUENCH_BASE_RADIUS = VALUES.QUENCH_BASE_RADIUS
grav_battery_tuning.QUENCH_RING_RATIO = VALUES.QUENCH_RING_RATIO
grav_battery_tuning.QUENCH_REF_L = VALUES.QUENCH_REF_L
grav_battery_tuning.MIN_QUENCH_BOIL_L = VALUES.MIN_QUENCH_BOIL_L
grav_battery_tuning.ARC_INTERVAL_SECONDS = VALUES.ARC_INTERVAL_SECONDS
grav_battery_tuning.ARC_PACKET_J = VALUES.ARC_PACKET_J
grav_battery_tuning.ARC_MIN_PACKET_J = VALUES.ARC_MIN_PACKET_J
grav_battery_tuning.ARC_RANGE = VALUES.ARC_RANGE
grav_battery_tuning.ARC_CUTOFF_J = VALUES.ARC_CUTOFF_J

-- Superconducting storage limit (J) as a function of helium temperature:
-- 50 MJ at 2.7 K, ~43 MJ at 4.22 K, ~13.3 MJ at 8.0 K, 1 MJ floor when dry
-- or at/above the 9.2 K critical temperature.
function grav_battery_tuning.capacity_j(temp_k: number, has_helium: boolean): number
    if not has_helium then
        return MIN_CAPACITY_J
    end
    if temp_k <= HELIUM_REF_K then
        return MAX_CAPACITY_J
    end
    if temp_k >= HELIUM_TC_K then
        return MIN_CAPACITY_J
    end
    local ratio = temp_k / HELIUM_TC_K
    local scaled = MAX_CAPACITY_J * (1.0 - ratio * ratio) / REF_FACTOR
    if scaled <= MIN_CAPACITY_J then
        return MIN_CAPACITY_J
    end
    if scaled >= MAX_CAPACITY_J then
        return MAX_CAPACITY_J
    end
    return scaled
end

-- Thermal dissipation (W) into the helium vessel: 100 W base + 60 W per MJ
-- stored, running in standby and blackouts alike.
function grav_battery_tuning.heat_w(charge_j: number): number
    local clamped = if charge_j > 0.0 then charge_j else 0.0
    return VALUES.BASE_HEAT_W + VALUES.PER_MJ_HEAT_W * (clamped / 1_000_000.0)
end

-- Temperature (K) at which the helium limit drops to `charge_j`, or nil when
-- `charge_j` sits at or below the 1 MJ floor and cannot quench.
function grav_battery_tuning.quench_temp_k(charge_j: number): number?
    if charge_j <= MIN_CAPACITY_J then
        return nil
    end
    if charge_j >= MAX_CAPACITY_J then
        return HELIUM_REF_K
    end
    local share = (charge_j / MAX_CAPACITY_J) * REF_FACTOR
    local rem = 1.0 - share
    if rem <= 0.0 then
        return HELIUM_REF_K
    end
    return HELIUM_TC_K * math.sqrt(rem)
end

-- Normalized thermal headroom in [0, 1] from current temperature to the
-- quench temperature for `charge_j`. Returns 1.0 when <= 1 MJ (cannot quench).
function grav_battery_tuning.margin_ratio(
    charge_j: number,
    temp_k: number,
    has_helium: boolean
): number
    if charge_j <= MIN_CAPACITY_J then
        return 1.0
    end
    if not has_helium then
        return 0.0
    end
    local t_quench = grav_battery_tuning.quench_temp_k(charge_j)
    if t_quench == nil then
        return 1.0
    end
    if temp_k >= t_quench then
        return 0.0
    end
    local span = t_quench - HELIUM_REF_K
    if span <= 1e-6 then
        return 0.0
    end
    local raw = (t_quench - temp_k) / span
    if raw <= 0.0 then
        return 0.0
    end
    if raw >= 1.0 then
        return 1.0
    end
    return raw
end

-- Highest matching alarm band record for the current thermal margin, or nil.
function grav_battery_tuning.alarm_for_margin(margin: number, exceeded: boolean): AlarmBand?
    if exceeded then
        return ALARM_BANDS[1]
    end
    for _, band in ALARM_BANDS do
        if margin <= band.below_margin then
            return band
        end
    end
    return nil
end

-- Estimated seconds until `capacity_j` drops to `charge_j` assuming no active
-- cooling, accounting for sensible heat, boil-off latent heat, and shrinking
-- thermal mass under a helium leak. Nil when `charge_j <= MIN_CAPACITY_J`.
function grav_battery_tuning.estimate_time_to_quench_s(
    charge_j: number,
    temp_k: number,
    helium_l: number,
    heat_capacity_j_per_k: number,
    leak_rate_l_s: number,
    has_helium: boolean
): number?
    if charge_j <= MIN_CAPACITY_J then
        return nil
    end
    if not has_helium or helium_l <= 0.0 then
        return 0.0
    end
    local cap_j = grav_battery_tuning.capacity_j(temp_k, true)
    if charge_j >= cap_j then
        return 0.0
    end
    local t_quench = grav_battery_tuning.quench_temp_k(charge_j)
    if t_quench == nil or temp_k >= t_quench then
        return 0.0
    end
    local watts = grav_battery_tuning.heat_w(charge_j)
        + (if leak_rate_l_s > 0.0 then leak_rate_l_s * VALUES.LEAK_AMBIENT_HEAT_W_PER_L_S else 0.0)
    if watts <= 0.0 then
        return nil
    end
    local c_eff = if heat_capacity_j_per_k > 0.0
        then heat_capacity_j_per_k
        else helium_l * HELIUM_LIQUID_CV_J_L_K
    local q_sensible = c_eff * (t_quench - temp_k)
    local q_latent = 0.0
    if temp_k < HELIUM_BOIL_K and t_quench > HELIUM_BOIL_K then
        q_latent = helium_l * BOIL_J_PER_L
    end
    local t_thermal = (q_sensible + q_latent) / watts
    if leak_rate_l_s > 0.0 then
        local t_drain = helium_l / leak_rate_l_s
        if t_drain <= 0.0 then
            return 0.0
        end
        return t_drain * (1.0 - math.exp(-t_thermal / t_drain))
    end
    return t_thermal
end

-- Whether `store.capacity_j` should be written to reach `target_j`.
function grav_battery_tuning.should_sync_capacity(
    current_j: number,
    target_j: number,
    charge_j: number
): boolean
    if current_j == target_j then
        return false
    end
    if (charge_j > current_j) ~= (charge_j > target_j) then
        return true
    end
    if target_j <= MIN_CAPACITY_J or target_j >= MAX_CAPACITY_J then
        return true
    end
    return math.abs(target_j - current_j) >= VALUES.CAPACITY_SYNC_EPSILON_J
end

-- Next rising and falling watch thresholds (K) for `sim.vessel.watch_temperature`.
function grav_battery_tuning.watch_targets(temp_k: number, charge_j: number): (number?, number?)
    local rise_k: number? = nil
    local t_quench = grav_battery_tuning.quench_temp_k(charge_j)
    local candidates: { number } = { HELIUM_BOIL_K, HELIUM_TC_K }
    if t_quench ~= nil and t_quench > HELIUM_REF_K then
        candidates[#candidates + 1] = t_quench
    end
    for _, target in candidates do
        if target > temp_k + 0.05 and (rise_k == nil or target < rise_k) then
            rise_k = target
        end
    end
    local cool_k: number? = nil
    if t_quench ~= nil and temp_k >= t_quench then
        local below = t_quench - VALUES.COOL_HYSTERESIS_K
        cool_k = if below > HELIUM_REF_K then below else HELIUM_REF_K
    elseif temp_k >= HELIUM_BOIL_K then
        cool_k = HELIUM_BOIL_K - VALUES.COOL_HYSTERESIS_K
    end
    return rise_k, cool_k
end

-- Gas moles to vent through the relief valve on one pass: overpressure vents
-- total vessel gas; cryogenic boil-off scales only with helium vapor moles.
function grav_battery_tuning.relief_vent_moles(
    temp_k: number,
    pressure_kpa: number,
    vessel_gas_moles: number,
    helium_gas_moles: number
): number
    if vessel_gas_moles <= 0.0 then
        return 0.0
    end
    if pressure_kpa > VALUES.RELIEF_KPA then
        local share = (pressure_kpa - VALUES.RELIEF_KPA) / pressure_kpa
        if share < VALUES.RELIEF_VENT_SHARE then
            share = VALUES.RELIEF_VENT_SHARE
        elseif share > 0.5 then
            share = 0.5
        end
        return vessel_gas_moles * share
    end
    if temp_k >= VALUES.RELIEF_TEMP_K and helium_gas_moles > VALUES.RELIEF_MIN_GAS_MOLES then
        local vent = (helium_gas_moles - VALUES.RELIEF_MIN_GAS_MOLES) * VALUES.RELIEF_VENT_SHARE
        return if vent < vessel_gas_moles then vent else vessel_gas_moles
    end
    return 0.0
end

-- Leak rate (L/s) mapped to a `structural_response` threshold id, or nil.
function grav_battery_tuning.leak_rate_for_threshold(threshold_id: string): number?
    for _, row in LEAK_THRESHOLDS do
        if row.id == threshold_id then
            return row.rate_l_s
        end
    end
    return nil
end

-- Liquid helium liters that `energy_j` can flash-boil.
function grav_battery_tuning.boilable_liters(energy_j: number, liquid_l: number): number
    if energy_j <= 0.0 or liquid_l <= 0.0 then
        return 0.0
    end
    local paid = energy_j / BOIL_J_PER_L
    return if paid < liquid_l then paid else liquid_l
end

-- Unclamped decompression-only quench blast radii in tiles:
-- outer = 39 * sqrt(boiled_l / 1000), scaled 18/37/39.
function grav_battery_tuning.quench_radii(_energy_j: number, boiled_l: number): QuenchRadii
    local boiled = if boiled_l > 0.0 then boiled_l else 0.0
    local term = boiled / VALUES.QUENCH_REF_L
    if term <= 0.0 then
        return { devastation = 0, heavy = 0, light = 0 }
    end
    local outer = VALUES.QUENCH_BASE_RADIUS * math.sqrt(term)
    local denom = QUENCH_RING_RATIO[3]
    return {
        devastation = outer * (QUENCH_RING_RATIO[1] / denom),
        heavy = outer * (QUENCH_RING_RATIO[2] / denom),
        light = outer,
    }
end

return grav_battery_tuning
