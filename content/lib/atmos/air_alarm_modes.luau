-- An air alarm's ten operating modes, and what each asks of the room's vents
-- and scrubbers (tg `air_alarm_modes.dm:33-226`). Pure: it reads one device's
-- disclosed settings and answers the write.
local air_alarm_modes = {}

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

export type PropertyValueMap = { [string]: boolean | number | string | { string } }

type PropertyRow = {
    value: any,
    min: number?,
    max: number?,
    options: { string }?,
}

local ONE_ATMOSPHERE = 101.325 -- code/__DEFINES/atmospherics/atmos_core.dm:25
local CYCLE_REPLACE_PRESSURE = ONE_ATMOSPHERE * 0.05 -- air_alarm_modes.dm:130 (5.06625 kPa)
local MAX_FILTER_SUBSTANCES = 16 -- engine MAX_SIEVE_SUBSTANCES

-- TfS room-device return-loop parameters (`structures/atmos/vent.luau`, `air_scrubber.luau`).
local VENT_DEADBAND_SCALE = 1.08 -- 109.431 / 101.325 kPa dead band
local SCRUBBER_DEFAULT_FLOOR_KPA = 100.0 -- structures/atmos/air_scrubber.luau:174
local SCRUBBER_DEFAULT_RATE_LPS = 5.0 -- structures/atmos/air_scrubber.luau:165
local SCRUBBER_FAST_RATE_LPS = 200.0 -- tg vent_scrubber.dm:26 (`volume_rate = 200`)

-- What Contaminated mode takes first when the filter cannot hold every gas:
-- carbon dioxide and the pack's poisons (content/substances/, `group`).
local TAKEN_FIRST: { [string]: boolean } = {
    co2 = true,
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
table.freeze(TAKEN_FIRST)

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

air_alarm_modes.MODES = MODES
air_alarm_modes.MODE_BY_ID = MODE_BY_ID
air_alarm_modes.MODE_BY_ACTION = MODE_BY_ACTION

local function clamp_number(value: number, lo: number, hi: number): number
    if value < lo then
        return lo
    elseif value > hi then
        return hi
    end
    return value
end

-- Scrubber filter roster for Contaminated mode (`air_alarm_modes.dm:65-69`):
-- every gas option except oxygen and nitrogen, prioritized for CO2 and
-- dangerous gases and capped at `MAX_FILTER_SUBSTANCES` (16).
function air_alarm_modes.contaminated_filter(options: { string }): { string }
    local out: { string } = {}
    local rest: { string } = {}
    for _, key in options do
        if not CONTAMINATED_EXCLUDED[key] then
            if TAKEN_FIRST[key] then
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

-- Property write for a vent (`vent` or `bidirectional_vent`) under `mode`
-- (`air_alarm_modes.dm:39-220`). Returns nil if `now` is not a vent.
function air_alarm_modes.vent_values_for_mode(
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

-- Property write for a gas air scrubber (`air_scrubber`) under `mode`
-- (`air_alarm_modes.dm:45-225`). Returns nil if `now` is not a gas scrubber.
function air_alarm_modes.scrubber_values_for_mode(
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
            filter = air_alarm_modes.contaminated_filter(filter_options),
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
function air_alarm_modes.should_cycle_replace(mode: AlarmModeId, pressure_kpa: number): boolean
    return mode == "cycle" and pressure_kpa < CYCLE_REPLACE_PRESSURE
end

return air_alarm_modes
