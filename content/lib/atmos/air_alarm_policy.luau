-- Air alarm modes and threshold limit value (TLV) tables, ported from tg's
-- `code/modules/atmospherics/machinery/air_alarm/` onto TfS's gas set and
-- room-device property surface. Pure policy module: no `sim` calls, safe in
-- prototype sandboxes and directly testable from specs.
local air_alarm_policy = {}

-- Alert severity ladder (`code/__DEFINES/atmospherics/atmos_machinery.dm:30-34`):
-- `none` = AIR_ALARM_ALERT_NONE (0), `warning` = AIR_ALARM_ALERT_WARNING (1 / minor),
-- `hazard` = AIR_ALARM_ALERT_HAZARD (2 / major).
export type AlertLevel = "none" | "warning" | "hazard"

export type TlvBound = "warning_min" | "hazard_min" | "warning_max" | "hazard_max"

export type TlvPreset = "standard" | "cold_room" | "kitchen" | "no_checks"

export type TlvRow = {
    read warning_min: number,
    read hazard_min: number,
    read warning_max: number,
    read hazard_max: number,
}

type MutableTlvRow = {
    warning_min: number,
    hazard_min: number,
    warning_max: number,
    hazard_max: number,
}

export type TlvOverrideEntry = {
    key: string,
    warning_min: number,
    hazard_min: number,
    warning_max: number,
    hazard_max: number,
}

export type TlvOverrides = { [string]: TlvRow }

export type AlarmModeId =
    "filtering"
    | "contaminated"
    | "draft"
    | "refill"
    | "cycle"
    | "siphon"
    | "panic_siphon"
    | "off"
    | "flood"
    | "vent_siphon"

export type AlarmModeSpec = {
    read id: AlarmModeId,
    read action_key: string,
    read label_key: string,
    read danger: boolean,
    read emag: boolean,
}

export type GasReading = {
    key: string,
    partial_kpa: number,
    share: number,
    moles: number,
    alert: AlertLevel,
}

export type AtmosEvaluation = {
    danger: AlertLevel,
    pressure_kpa: number,
    temp_k: number,
    pressure_alert: AlertLevel,
    temp_alert: AlertLevel,
    gases: { GasReading },
    warning_key: string?,
}

export type ThresholdEdit = {
    kind: "set" | "reset",
    metric: string,
    bound: TlvBound | "all",
    value: number?,
}

export type PropertyValueMap = { [string]: boolean | number | string | { string } }

type PropertyRow = {
    value: any,
    min: number?,
    max: number?,
    options: { string }?,
}

-- Physical & tg reference constants (tgstation commit 5ee81d694bd1f15bb4f39e3da49918ead35de4ca).
local ONE_ATMOSPHERE = 101.325 -- code/__DEFINES/atmospherics/atmos_core.dm:25
local T0C = 273.15 -- code/__DEFINES/atmospherics/atmos_core.dm:14
local COLD_ROOM_TEMP = 259.15 -- code/__DEFINES/atmospherics/atmos_core.dm:33
local BODYTEMP_NORMAL = 310.15 -- code/__DEFINES/atmospherics/atmos_mob_interaction.dm:56
local BODYTEMP_HEAT_WARNING_1 = BODYTEMP_NORMAL + 30 -- atmos_mob_interaction.dm:84,104 (340.15 K)
local BODYTEMP_COLD_WARNING_1 = BODYTEMP_NORMAL - 40 -- atmos_mob_interaction.dm:90,106 (270.15 K)
local HAZARD_HIGH_PRESSURE = 550 -- atmos_mob_interaction.dm:39 (kPa)
local WARNING_HIGH_PRESSURE = 325 -- atmos_mob_interaction.dm:41 (kPa)
local WARNING_LOW_PRESSURE = 50 -- atmos_mob_interaction.dm:43 (kPa)
local HAZARD_LOW_PRESSURE = 20 -- atmos_mob_interaction.dm:45 (kPa)
local TLV_VALUE_IGNORE = -1 -- code/__DEFINES/atmospherics/atmos_machinery.dm:73
local CYCLE_REPLACE_PRESSURE = ONE_ATMOSPHERE * 0.05 -- air_alarm_modes.dm:130 (5.06625 kPa)
local WARNING_COOLDOWN_S = 10 -- _air_alarm.dm:1 (AIRALARM_WARNING_COOLDOWN)
local MAX_FILTER_SUBSTANCES = 16 -- engine MAX_SIEVE_SUBSTANCES

-- TfS room-device return-loop parameters (`structures/atmos/vent.luau`, `air_scrubber.luau`).
local VENT_DEADBAND_SCALE = 1.08 -- 109.431 / 101.325 kPa dead band
local SCRUBBER_DEFAULT_FLOOR_KPA = 100.0 -- structures/atmos/air_scrubber.luau:174
local SCRUBBER_DEFAULT_RATE_LPS = 5.0 -- structures/atmos/air_scrubber.luau:165
local SCRUBBER_FAST_RATE_LPS = 200.0 -- tg vent_scrubber.dm:26 (`volume_rate = 200`)

air_alarm_policy.ONE_ATMOSPHERE = ONE_ATMOSPHERE
air_alarm_policy.T0C = T0C
air_alarm_policy.COLD_ROOM_TEMP = COLD_ROOM_TEMP
air_alarm_policy.TLV_VALUE_IGNORE = TLV_VALUE_IGNORE
air_alarm_policy.CYCLE_REPLACE_PRESSURE = CYCLE_REPLACE_PRESSURE
air_alarm_policy.WARNING_COOLDOWN_S = WARNING_COOLDOWN_S
air_alarm_policy.MAX_FILTER_SUBSTANCES = MAX_FILTER_SUBSTANCES
air_alarm_policy.SCRUBBER_DEFAULT_FLOOR_KPA = SCRUBBER_DEFAULT_FLOOR_KPA
air_alarm_policy.SCRUBBER_DEFAULT_RATE_LPS = SCRUBBER_DEFAULT_RATE_LPS
air_alarm_policy.SCRUBBER_FAST_RATE_LPS = SCRUBBER_FAST_RATE_LPS

local function freeze_tlv(
    warning_min: number,
    hazard_min: number,
    warning_max: number,
    hazard_max: number
): TlvRow
    local row: TlvRow = {
        warning_min = warning_min,
        hazard_min = hazard_min,
        warning_max = warning_max,
        hazard_max = hazard_max,
    }
    table.freeze(row)
    return row
end

-- Default TLV rows (`air_alarm_thresholds.dm:66-117`).
local TLV_NO_CHECKS: TlvRow = freeze_tlv(
    TLV_VALUE_IGNORE,
    TLV_VALUE_IGNORE,
    TLV_VALUE_IGNORE,
    TLV_VALUE_IGNORE
)

local TLV_DANGEROUS: TlvRow = freeze_tlv(
    TLV_VALUE_IGNORE,
    TLV_VALUE_IGNORE,
    0.2,
    0.5
)

local TLV_OXYGEN: TlvRow = freeze_tlv(
    19,
    16,
    TLV_VALUE_IGNORE,
    TLV_VALUE_IGNORE
)

local TLV_CARBON_DIOXIDE: TlvRow = freeze_tlv(
    TLV_VALUE_IGNORE,
    TLV_VALUE_IGNORE,
    5,
    10
)

local TLV_PRESSURE: TlvRow = freeze_tlv(
    WARNING_LOW_PRESSURE,
    HAZARD_LOW_PRESSURE,
    WARNING_HIGH_PRESSURE,
    HAZARD_HIGH_PRESSURE
)

local TLV_TEMPERATURE: TlvRow = freeze_tlv(
    BODYTEMP_COLD_WARNING_1 + 10,
    BODYTEMP_COLD_WARNING_1,
    BODYTEMP_HEAT_WARNING_1 - 27,
    BODYTEMP_HEAT_WARNING_1
)

local TLV_COLD_ROOM_PRESSURE: TlvRow = freeze_tlv(
    ONE_ATMOSPHERE * 0.9,
    ONE_ATMOSPHERE * 0.8,
    ONE_ATMOSPHERE * 1.1,
    ONE_ATMOSPHERE * 1.2
)

local TLV_COLD_ROOM_TEMPERATURE: TlvRow = freeze_tlv(
    COLD_ROOM_TEMP - 20,
    COLD_ROOM_TEMP - 40,
    COLD_ROOM_TEMP + 20,
    COLD_ROOM_TEMP + 40
)

local TLV_KITCHEN_TEMPERATURE: TlvRow = freeze_tlv(
    COLD_ROOM_TEMP - 20,
    COLD_ROOM_TEMP - 40,
    BODYTEMP_HEAT_WARNING_1 - 27,
    BODYTEMP_HEAT_WARNING_1
)

-- Gases that inherit `/datum/tlv/dangerous` (`_air_alarm.dm:115-116`): every
-- `group = "poison"` atmospheric gas in `content/substances/` (matching tg's
-- `GAS_DANGEROUS` in `gas_types.dm:111,149,175,233` plus TfS toxic gases).
local DANGEROUS_GASES: { string } = {
    "ammonia",
    "chlorine",
    "fluorine",
    "hcn",
    "hydrogen",
    "n2o",
    "plasma",
    "tritium",
    "uf6",
}
table.freeze(DANGEROUS_GASES)

local DANGEROUS_GAS_SET: { [string]: boolean } = {
    ammonia = true,
    chlorine = true,
    fluorine = true,
    hcn = true,
    hydrogen = true,
    n2o = true,
    plasma = true,
    tritium = true,
    uf6 = true,
}
table.freeze(DANGEROUS_GAS_SET)

-- Ordered baseline gas roster checked on every non-vacuum room evaluation
-- (`_air_alarm.dm:111-118`, `591-594`).
local MONITORED_GASES: { string } = {
    "o2",
    "co2",
    "ammonia",
    "chlorine",
    "fluorine",
    "hcn",
    "hydrogen",
    "n2o",
    "plasma",
    "tritium",
    "uf6",
}
table.freeze(MONITORED_GASES)

-- Breathable / filler gases left unscrubbed by Contaminated mode
-- (`air_alarm_modes.dm:66`: oxygen, nitrogen; TfS has no pluoxium).
local CONTAMINATED_EXCLUDED: { [string]: boolean } = {
    o2 = true,
    n2 = true,
}
table.freeze(CONTAMINATED_EXCLUDED)

local function freeze_mode(
    id: AlarmModeId,
    action_key: string,
    label_key: string,
    danger: boolean,
    emag: boolean
): AlarmModeSpec
    local spec: AlarmModeSpec = {
        id = id,
        action_key = action_key,
        label_key = label_key,
        danger = danger,
        emag = emag,
    }
    table.freeze(spec)
    return spec
end

-- All ten tg air alarm modes (`air_alarm_modes.dm:33-226`).
local MODES: { AlarmModeSpec } = {
    freeze_mode("filtering", "mode_filtering", "lunatic/tfs:ui.air_alarm.mode.filtering", false, false),
    freeze_mode("contaminated", "mode_contaminated", "lunatic/tfs:ui.air_alarm.mode.contaminated", false, false),
    freeze_mode("draft", "mode_draft", "lunatic/tfs:ui.air_alarm.mode.draft", false, false),
    freeze_mode("refill", "mode_refill", "lunatic/tfs:ui.air_alarm.mode.refill", true, false),
    freeze_mode("cycle", "mode_cycle", "lunatic/tfs:ui.air_alarm.mode.cycle", true, false),
    freeze_mode("siphon", "mode_siphon", "lunatic/tfs:ui.air_alarm.mode.siphon", true, false),
    freeze_mode("panic_siphon", "mode_panic_siphon", "lunatic/tfs:ui.air_alarm.mode.panic_siphon", true, false),
    freeze_mode("off", "mode_off", "lunatic/tfs:ui.air_alarm.mode.off", false, false),
    freeze_mode("flood", "mode_flood", "lunatic/tfs:ui.air_alarm.mode.flood", true, true),
    freeze_mode("vent_siphon", "mode_vent_siphon", "lunatic/tfs:ui.air_alarm.mode.vent_siphon", true, true),
}
table.freeze(MODES)

local MODE_BY_ID: { [string]: AlarmModeSpec } = {}
local MODE_BY_ACTION: { [string]: AlarmModeSpec } = {}
for _, spec in MODES do
    MODE_BY_ID[spec.id] = spec
    MODE_BY_ACTION[spec.action_key] = spec
end
table.freeze(MODE_BY_ID)
table.freeze(MODE_BY_ACTION)

local PRESET_BY_ACTION: { [string]: TlvPreset } = {
    preset_standard = "standard",
    preset_cold_room = "cold_room",
    preset_kitchen = "kitchen",
    preset_no_checks = "no_checks",
}
table.freeze(PRESET_BY_ACTION)

local VALID_BOUNDS: { [string]: boolean } = {
    warning_min = true,
    hazard_min = true,
    warning_max = true,
    hazard_max = true,
}
table.freeze(VALID_BOUNDS)

-- Spoken pressure/temperature hazard warnings (`_air_alarm.dm:602-624`).
local WARNING_KEYS: { [string]: string } = {
    low_pressure_low_temp = "lunatic/tfs:lib.air_alarm.warn_low_pressure_low_temp",
    low_pressure_high_temp = "lunatic/tfs:lib.air_alarm.warn_low_pressure_high_temp",
    high_pressure_high_temp = "lunatic/tfs:lib.air_alarm.warn_high_pressure_high_temp",
    high_pressure_low_temp = "lunatic/tfs:lib.air_alarm.warn_high_pressure_low_temp",
    low_pressure = "lunatic/tfs:lib.air_alarm.warn_low_pressure",
    high_pressure = "lunatic/tfs:lib.air_alarm.warn_high_pressure",
    low_temp = "lunatic/tfs:lib.air_alarm.warn_low_temp",
    high_temp = "lunatic/tfs:lib.air_alarm.warn_high_temp",
}
table.freeze(WARNING_KEYS)

air_alarm_policy.MODES = MODES
air_alarm_policy.MODE_BY_ID = MODE_BY_ID
air_alarm_policy.MODE_BY_ACTION = MODE_BY_ACTION
air_alarm_policy.PRESET_BY_ACTION = PRESET_BY_ACTION
air_alarm_policy.DANGEROUS_GASES = DANGEROUS_GASES
air_alarm_policy.MONITORED_GASES = MONITORED_GASES
air_alarm_policy.WARNING_KEYS = WARNING_KEYS

local function alert_rank(level: AlertLevel): number
    if level == "hazard" then
        return 2
    elseif level == "warning" then
        return 1
    end
    return 0
end

local function worse_alert(a: AlertLevel, b: AlertLevel): AlertLevel
    return if alert_rank(a) >= alert_rank(b) then a else b
end

local function clamp_number(value: number, lo: number, hi: number): number
    if value < lo then
        return lo
    elseif value > hi then
        return hi
    end
    return value
end

local function finite_number(text: string): number?
    local n = tonumber(text)
    if n == nil or n ~= n or math.abs(n) == math.huge then
        return nil
    end
    return n
end

local function valid_metric_key(word: string): boolean
    if #word == 0 or #word > 24 then
        return false
    end
    return string.match(word, "^[a-z][a-z0-9_]*$") ~= nil
end

local function rows_equal(a: TlvRow, b: TlvRow): boolean
    return a.warning_min == b.warning_min
        and a.hazard_min == b.hazard_min
        and a.warning_max == b.warning_max
        and a.hazard_max == b.hazard_max
end

local function copy_tlv(row: TlvRow): MutableTlvRow
    return {
        warning_min = row.warning_min,
        hazard_min = row.hazard_min,
        warning_max = row.warning_max,
        hazard_max = row.hazard_max,
    }
end

-- Check one value against a TLV row (`air_alarm_thresholds.dm:22-32`).
-- Hazard bounds are checked before warning bounds, with inclusive `>=`/`<=`.
local function check_value_local(tlv: TlvRow, value: number): AlertLevel
    if tlv.hazard_max ~= TLV_VALUE_IGNORE and value >= tlv.hazard_max then
        return "hazard"
    end
    if tlv.hazard_min ~= TLV_VALUE_IGNORE and value <= tlv.hazard_min then
        return "hazard"
    end
    if tlv.warning_max ~= TLV_VALUE_IGNORE and value >= tlv.warning_max then
        return "warning"
    end
    if tlv.warning_min ~= TLV_VALUE_IGNORE and value <= tlv.warning_min then
        return "warning"
    end
    return "none"
end

-- Default TLV for `key` under `preset` (`_air_alarm.dm:105-120,648-667`,
-- `air_alarm_thresholds.dm:66-117`).
local function default_tlv_local(key: string, preset: TlvPreset?): TlvRow
    if preset == "no_checks" then
        return TLV_NO_CHECKS
    end
    if key == "pressure" then
        if preset == "cold_room" then
            return TLV_COLD_ROOM_PRESSURE
        end
        return TLV_PRESSURE
    end
    if key == "temperature" then
        if preset == "cold_room" then
            return TLV_COLD_ROOM_TEMPERATURE
        elseif preset == "kitchen" then
            return TLV_KITCHEN_TEMPERATURE
        end
        return TLV_TEMPERATURE
    end
    if key == "o2" then
        return TLV_OXYGEN
    end
    if key == "co2" then
        return TLV_CARBON_DIOXIDE
    end
    if DANGEROUS_GAS_SET[key] then
        return TLV_DANGEROUS
    end
    return TLV_NO_CHECKS
end

local function effective_tlv_local(key: string, overrides: TlvOverrides?, preset: TlvPreset?): TlvRow
    if overrides ~= nil then
        local custom = overrides[key]
        if custom ~= nil then
            return custom
        end
    end
    return default_tlv_local(key, preset)
end

-- Resolve tg's spoken pressure/temperature warning key (`_air_alarm.dm:597-624`).
local function warning_key_local(
    pressure_tlv: TlvRow,
    temp_tlv: TlvRow,
    pressure_kpa: number,
    temp_k: number
): string?
    local high_p = pressure_tlv.hazard_max ~= TLV_VALUE_IGNORE and pressure_kpa >= pressure_tlv.hazard_max
    local low_p = pressure_tlv.hazard_min ~= TLV_VALUE_IGNORE and pressure_kpa <= pressure_tlv.hazard_min
    local high_t = temp_tlv.hazard_max ~= TLV_VALUE_IGNORE and temp_k >= temp_tlv.hazard_max
    local low_t = temp_tlv.hazard_min ~= TLV_VALUE_IGNORE and temp_k <= temp_tlv.hazard_min
    if low_p and low_t then
        return WARNING_KEYS.low_pressure_low_temp
    elseif low_p and high_t then
        return WARNING_KEYS.low_pressure_high_temp
    elseif high_p and high_t then
        return WARNING_KEYS.high_pressure_high_temp
    elseif high_p and low_t then
        return WARNING_KEYS.high_pressure_low_temp
    elseif low_p then
        return WARNING_KEYS.low_pressure
    elseif high_p then
        return WARNING_KEYS.high_pressure
    elseif low_t then
        return WARNING_KEYS.low_temp
    elseif high_t then
        return WARNING_KEYS.high_temp
    end
    return nil
end

function air_alarm_policy.alert_rank(level: AlertLevel): number
    return alert_rank(level)
end

function air_alarm_policy.worse_alert(a: AlertLevel, b: AlertLevel): AlertLevel
    return worse_alert(a, b)
end

function air_alarm_policy.default_tlv(key: string, preset: TlvPreset?): TlvRow
    return default_tlv_local(key, preset)
end

function air_alarm_policy.effective_tlv(
    key: string,
    overrides: TlvOverrides?,
    preset: TlvPreset?
): TlvRow
    return effective_tlv_local(key, overrides, preset)
end

function air_alarm_policy.check_value(tlv: TlvRow, value: number): AlertLevel
    return check_value_local(tlv, value)
end

function air_alarm_policy.warning_key_for(
    pressure_tlv: TlvRow,
    temp_tlv: TlvRow,
    pressure_kpa: number,
    temp_k: number
): string?
    return warning_key_local(pressure_tlv, temp_tlv, pressure_kpa, temp_k)
end

-- Evaluate a tile's `MatterRead` against the active TLV table (`_air_alarm.dm:573-637`).
-- Partial pressures divide by total GAS moles (excluding condensed liquid/solid phases).
function air_alarm_policy.evaluate_matter(
    read: MatterRead,
    overrides: TlvOverrides?,
    preset: TlvPreset?
): AtmosEvaluation
    local pressure_kpa = read.pressure_kpa
    local temp_k = read.temp_k
    local pressure_tlv = effective_tlv_local("pressure", overrides, preset)
    local temp_tlv = effective_tlv_local("temperature", overrides, preset)
    local pressure_alert = check_value_local(pressure_tlv, pressure_kpa)
    local temp_alert = check_value_local(temp_tlv, temp_k)
    local danger = worse_alert(pressure_alert, temp_alert)

    local total_gas_moles = 0.0
    local gas_moles: { [string]: number } = {}
    for key, phases in read.contents do
        local g = phases.gas
        if g ~= nil and g > 0 then
            gas_moles[key] = g
            total_gas_moles += g
        end
    end

    local gases: { GasReading } = {}
    if total_gas_moles > 0 then
        local seen: { [string]: boolean } = {}
        local extra_keys: { string } = {}
        for _, key in MONITORED_GASES do
            seen[key] = true
        end
        for key in gas_moles do
            if not seen[key] then
                seen[key] = true
                extra_keys[#extra_keys + 1] = key
            end
        end
        if overrides ~= nil then
            for key in overrides do
                if key ~= "pressure" and key ~= "temperature" and not seen[key] then
                    seen[key] = true
                    extra_keys[#extra_keys + 1] = key
                end
            end
        end
        table.sort(extra_keys)

        local function inspect_gas(key: string)
            local moles = gas_moles[key] or 0.0
            local share = moles / total_gas_moles
            local partial_kpa = pressure_kpa * share
            local gas_alert = check_value_local(effective_tlv_local(key, overrides, preset), partial_kpa)
            danger = worse_alert(danger, gas_alert)
            if moles > 0 or gas_alert ~= "none" or key == "o2" or key == "co2" then
                gases[#gases + 1] = {
                    key = key,
                    partial_kpa = partial_kpa,
                    share = share,
                    moles = moles,
                    alert = gas_alert,
                }
            end
        end

        for _, key in MONITORED_GASES do
            inspect_gas(key)
        end
        for _, key in extra_keys do
            inspect_gas(key)
        end
    end

    local warning_key: string? = nil
    if danger ~= "none" then
        warning_key = warning_key_local(pressure_tlv, temp_tlv, pressure_kpa, temp_k)
    end
    return {
        danger = danger,
        pressure_kpa = pressure_kpa,
        temp_k = temp_k,
        pressure_alert = pressure_alert,
        temp_alert = temp_alert,
        gases = gases,
        warning_key = warning_key,
    }
end

function air_alarm_policy.overrides_from_entries(entries: { TlvOverrideEntry }?): TlvOverrides
    local out: TlvOverrides = {}
    if entries == nil then
        return out
    end
    for _, row in entries do
        out[row.key] = {
            warning_min = row.warning_min,
            hazard_min = row.hazard_min,
            warning_max = row.warning_max,
            hazard_max = row.hazard_max,
        }
    end
    return out
end

function air_alarm_policy.overrides_to_entries(overrides: TlvOverrides): { TlvOverrideEntry }
    local keys: { string } = {}
    for key in overrides do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    local out: { TlvOverrideEntry } = {}
    for _, key in keys do
        if #out >= 32 then
            break
        end
        local row = overrides[key]
        out[#out + 1] = {
            key = key,
            warning_min = row.warning_min,
            hazard_min = row.hazard_min,
            warning_max = row.warning_max,
            hazard_max = row.hazard_max,
        }
    end
    return out
end

-- Parse `<metric> <bound|all> <number|off|ignore|-1>` (`_air_alarm.dm:458-468`,
-- `air_alarm_thresholds.dm:40-49`). Returns nil on malformed input.
function air_alarm_policy.parse_threshold_set(raw: string): ThresholdEdit?
    local metric, bound, raw_value = string.match(raw, "^%s*([%w_]+)%s+([%w_]+)%s+([^%s]+)%s*$")
    if metric == nil or bound == nil or raw_value == nil then
        return nil
    end
    local metric_key = string.lower(metric)
    if not valid_metric_key(metric_key) then
        return nil
    end
    local bound_key = string.lower(bound)
    if bound_key ~= "all" and not VALID_BOUNDS[bound_key] then
        return nil
    end
    local lowered = string.lower(raw_value)
    local value: number?
    if lowered == "off" or lowered == "ignore" then
        value = TLV_VALUE_IGNORE
    else
        local parsed = finite_number(raw_value)
        if parsed == nil then
            return nil
        end
        if parsed < 0 and parsed ~= TLV_VALUE_IGNORE then
            return nil
        end
        value = parsed
    end
    return {
        kind = "set",
        metric = metric_key,
        bound = bound_key :: TlvBound | "all",
        value = value,
    }
end

-- Parse `all` or `<metric> [bound|all]` (`_air_alarm.dm:470-479`,
-- `air_alarm_thresholds.dm:56-64`). Returns nil on malformed input.
function air_alarm_policy.parse_threshold_reset(raw: string): ThresholdEdit?
    local single = string.match(raw, "^%s*([%w_]+)%s*$")
    if single ~= nil then
        local lowered = string.lower(single)
        if lowered == "all" then
            return { kind = "reset", metric = "all", bound = "all" }
        end
        if not valid_metric_key(lowered) then
            return nil
        end
        return { kind = "reset", metric = lowered, bound = "all" }
    end
    local metric, bound = string.match(raw, "^%s*([%w_]+)%s+([%w_]+)%s*$")
    if metric == nil or bound == nil then
        return nil
    end
    local metric_key = string.lower(metric)
    if not valid_metric_key(metric_key) then
        return nil
    end
    local bound_key = string.lower(bound)
    if bound_key ~= "all" and not VALID_BOUNDS[bound_key] then
        return nil
    end
    return {
        kind = "reset",
        metric = metric_key,
        bound = bound_key :: TlvBound | "all",
    }
end

function air_alarm_policy.apply_threshold_edit(
    overrides: TlvOverrides,
    edit: ThresholdEdit,
    preset: TlvPreset?
): TlvOverrides
    local next_map: TlvOverrides = {}
    for key, row in overrides do
        next_map[key] = copy_tlv(row)
    end
    if edit.kind == "reset" and edit.metric == "all" then
        return {}
    end
    local base = default_tlv_local(edit.metric, preset)
    local updated = copy_tlv(next_map[edit.metric] or base)
    if edit.kind == "reset" then
        if edit.bound == "all" then
            next_map[edit.metric] = nil
            return next_map
        end
        if edit.bound == "warning_min" then
            updated.warning_min = base.warning_min
        elseif edit.bound == "hazard_min" then
            updated.hazard_min = base.hazard_min
        elseif edit.bound == "warning_max" then
            updated.warning_max = base.warning_max
        elseif edit.bound == "hazard_max" then
            updated.hazard_max = base.hazard_max
        end
    else
        local value = edit.value
        if value == nil then
            return next_map
        end
        if edit.bound == "all" then
            updated.warning_min = value
            updated.hazard_min = value
            updated.warning_max = value
            updated.hazard_max = value
        elseif edit.bound == "warning_min" then
            updated.warning_min = value
        elseif edit.bound == "hazard_min" then
            updated.hazard_min = value
        elseif edit.bound == "warning_max" then
            updated.warning_max = value
        elseif edit.bound == "hazard_max" then
            updated.hazard_max = value
        end
    end
    if rows_equal(updated, base) then
        next_map[edit.metric] = nil
    else
        next_map[edit.metric] = updated
    end
    return next_map
end

-- Scrubber filter roster for Contaminated mode (`air_alarm_modes.dm:65-69`):
-- every gas option except oxygen and nitrogen, prioritized for CO2 and
-- dangerous gases and capped at `MAX_FILTER_SUBSTANCES` (16).
function air_alarm_policy.contaminated_filter(options: { string }): { string }
    local out: { string } = {}
    local rest: { string } = {}
    for _, key in options do
        if not CONTAMINATED_EXCLUDED[key] then
            if key == "co2" or DANGEROUS_GAS_SET[key] then
                if #out < MAX_FILTER_SUBSTANCES then
                    out[#out + 1] = key
                end
            else
                rest[#rest + 1] = key
            end
        end
    end
    for _, key in rest do
        if #out >= MAX_FILTER_SUBSTANCES then
            break
        end
        out[#out + 1] = key
    end
    return out
end

local function vent_release_values(target: number, max_kpa: number): PropertyValueMap
    local clamped = clamp_number(target, 0.0, max_kpa)
    local siphon_above = clamp_number(clamped * VENT_DEADBAND_SCALE, clamped, max_kpa)
    return {
        on = true,
        target_kpa = clamped,
        release_below_kpa = clamped,
        siphon_above_kpa = siphon_above,
    }
end

-- Property write for a joined vent (`vent` or `bidirectional_vent`) under `mode`
-- (`air_alarm_modes.dm:39-220`). Returns nil if `now` is not a vent.
function air_alarm_policy.vent_values_for_mode(
    mode: AlarmModeId,
    now: { [string]: any }
): PropertyValueMap?
    local target_row = now.target_kpa :: PropertyRow?
    local siphon_row = now.siphon_above_kpa :: PropertyRow?
    if now.release_below_kpa == nil or target_row == nil then
        return nil
    end
    -- `target_kpa` is rank 1 in the dead-band chain so `order_bounds` clips its
    -- `max` to `siphon_above_kpa.value`; read the machine ceiling off rank 2.
    local max_kpa = if siphon_row ~= nil and type(siphon_row.max) == "number"
        then siphon_row.max
        elseif type(target_row.max) == "number" then target_row.max
        else 4500.0
    if mode == "filtering" or mode == "contaminated" then
        return vent_release_values(ONE_ATMOSPHERE, max_kpa)
    elseif mode == "draft" then
        return vent_release_values(ONE_ATMOSPHERE * 2, max_kpa)
    elseif mode == "refill" then
        return vent_release_values(ONE_ATMOSPHERE * 3, max_kpa)
    elseif mode == "cycle" or mode == "siphon" or mode == "panic_siphon" or mode == "off" then
        return { on = false }
    elseif mode == "flood" then
        return {
            on = true,
            target_kpa = max_kpa,
            release_below_kpa = max_kpa,
            siphon_above_kpa = max_kpa,
        }
    elseif mode == "vent_siphon" then
        return {
            on = true,
            target_kpa = 0.0,
            release_below_kpa = 0.0,
            siphon_above_kpa = 0.0,
        }
    end
    return nil
end

local function pick_service(row: PropertyRow?, widenet: boolean): string?
    if row == nil or type(row.options) ~= "table" then
        return nil
    end
    local options = row.options
    local want = if widenet then "9" else "1"
    if table.find(options, want) ~= nil then
        return want
    end
    if #options == 0 then
        return nil
    end
    return if widenet then options[#options] else options[1]
end

-- Property write for a joined gas air scrubber (`air_scrubber`) under `mode`
-- (`air_alarm_modes.dm:45-225`). Returns nil if `now` is not a gas scrubber.
function air_alarm_policy.scrubber_values_for_mode(
    mode: AlarmModeId,
    now: { [string]: any }
): PropertyValueMap?
    if now.whole_air == nil or now.floor_kpa == nil then
        return nil
    end
    if mode == "off" or mode == "flood" or mode == "vent_siphon" then
        return { on = false }
    end
    local floor_row = now.floor_kpa :: PropertyRow?
    local rate_row = now.rate_lps :: PropertyRow?
    local filter_row = now.filter :: PropertyRow?
    local service_row = now.service :: PropertyRow?
    local floor_max = if floor_row ~= nil and type(floor_row.max) == "number" then floor_row.max else 4500.0
    local rate_max = if rate_row ~= nil and type(rate_row.max) == "number" then rate_row.max else SCRUBBER_FAST_RATE_LPS
    local filter_options: { string } = if filter_row ~= nil and type(filter_row.options) == "table"
        then filter_row.options
        else {}

    if mode == "filtering" or mode == "refill" then
        local filter_set: { string } = if table.find(filter_options, "co2") ~= nil
            then { "co2" }
            else {}
        local out: { [string]: boolean | number | string | { string } } = {
            on = true,
            whole_air = false,
            floor_kpa = clamp_number(SCRUBBER_DEFAULT_FLOOR_KPA, 0.0, floor_max),
            rate_lps = clamp_number(SCRUBBER_DEFAULT_RATE_LPS, 0.0, rate_max),
            filter = filter_set,
        }
        local svc = pick_service(service_row, false)
        if svc ~= nil then
            out.service = svc
        end
        return out
    elseif mode == "contaminated" then
        local out: { [string]: boolean | number | string | { string } } = {
            on = true,
            whole_air = false,
            floor_kpa = clamp_number(SCRUBBER_DEFAULT_FLOOR_KPA, 0.0, floor_max),
            rate_lps = clamp_number(SCRUBBER_FAST_RATE_LPS, 0.0, rate_max),
            filter = air_alarm_policy.contaminated_filter(filter_options),
        }
        local svc = pick_service(service_row, true)
        if svc ~= nil then
            out.service = svc
        end
        return out
    elseif mode == "draft" or mode == "siphon" or mode == "panic_siphon" or mode == "cycle" then
        local widenet = mode == "panic_siphon" or mode == "cycle"
        local out: { [string]: boolean | number | string | { string } } = {
            on = true,
            whole_air = true,
            floor_kpa = 0.0,
            rate_lps = clamp_number(SCRUBBER_FAST_RATE_LPS, 0.0, rate_max),
        }
        local svc = pick_service(service_row, widenet)
        if svc ~= nil then
            out.service = svc
        end
        return out
    end
    return nil
end

-- Whether Cycle mode has depressurized enough to switch to Filtering
-- (`air_alarm_modes.dm:129-143`: `pressure < ONE_ATMOSPHERE * 0.05`).
function air_alarm_policy.should_cycle_replace(mode: AlarmModeId, pressure_kpa: number): boolean
    return mode == "cycle" and pressure_kpa < CYCLE_REPLACE_PRESSURE
end

function air_alarm_policy.message_keys(): { string }
    return {
        WARNING_KEYS.low_pressure_low_temp,
        WARNING_KEYS.low_pressure_high_temp,
        WARNING_KEYS.high_pressure_high_temp,
        WARNING_KEYS.high_pressure_low_temp,
        WARNING_KEYS.low_pressure,
        WARNING_KEYS.high_pressure,
        WARNING_KEYS.low_temp,
        WARNING_KEYS.high_temp,
        "lunatic/tfs:ui.air_alarm.offline",
        "lunatic/tfs:ui.air_alarm.locked",
        "lunatic/tfs:ui.air_alarm.emag_required",
        "lunatic/tfs:ui.air_alarm.invalid_threshold",
    }
end

return air_alarm_policy
