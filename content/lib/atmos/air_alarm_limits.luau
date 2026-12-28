-- What air an air alarm calls bad: its limits, their presets, one alarm's own
-- changes to them, and how a panel offers them.
--
-- The rows are tg's threshold limit values (`air_alarm_thresholds.dm:66-117`,
-- tgstation 5ee81d694bd1), but where a body of this pack is hurt sooner
-- (lib/breathing.luau, content/substances/) the body's number wins. Pure: no
-- `sim` call, so a prototype file and a spec may load it.
local netmsg = require("@lib/netmsg")

local air_alarm_limits = {}

-- `none` reads well, `warning` is worth a look, `hazard` hurts people.
export type AlertLevel = "none" | "warning" | "hazard"
export type LimitBound = "hazard_min" | "warning_min" | "warning_max" | "hazard_max"
export type LimitPreset = "standard" | "cold_room" | "kitchen" | "no_checks"
export type LimitUnit = "kpa" | "k"

-- Each bound in kPa, or kelvin for temperature; `NO_LIMIT` checks nothing.
export type LimitRow = {
    read hazard_min: number,
    read warning_min: number,
    read warning_max: number,
    read hazard_max: number,
}
export type LimitOverrides = { [string]: LimitRow }
export type LimitEntry = {
    key: string,
    hazard_min: number,
    warning_min: number,
    warning_max: number,
    hazard_max: number,
}

-- One gas and what it is judged by.
export type GasLimit = { read key: string, read cause: netmsg.AirCause, read limit: LimitRow }
export type LimitSet = {
    read pressure: LimitRow,
    read temperature: LimitRow,
    read gases: { GasLimit },
}

export type LimitEdit = {
    kind: "set" | "reset",
    metric: string,
    bound: LimitBound | "all",
    value: number?,
}
export type EditRefusal = "unknown" | "order"

export type Bookmark = { read value: number, read label: string }
-- How far a metric's slider runs, and the values worth finding on it.
export type LimitScale = {
    read unit: LimitUnit,
    read min: number,
    read max: number,
    read step: number,
    read decimals: number,
    read bookmarks: { Bookmark },
}

local NO_LIMIT = -1 -- code/__DEFINES/atmospherics/atmos_machinery.dm:73
local ONE_ATMOSPHERE = 101.325 -- atmos_core.dm:25
local COLD_ROOM_TEMP = 259.15 -- atmos_core.dm:33
local BODY_TEMP = 310.15 -- atmos_mob_interaction.dm:56
local HEAT_HAZARD = BODY_TEMP + 30 -- atmos_mob_interaction.dm:84,104
local COLD_HAZARD = BODY_TEMP - 40 -- atmos_mob_interaction.dm:90,106

air_alarm_limits.NO_LIMIT = NO_LIMIT
air_alarm_limits.ONE_ATMOSPHERE = ONE_ATMOSPHERE

-- The bounds in the order they must keep.
air_alarm_limits.BOUNDS = table.freeze({
    "hazard_min",
    "warning_min",
    "warning_max",
    "hazard_max",
} :: { LimitBound })

local function row(
    hazard_min: number,
    warning_min: number,
    warning_max: number,
    hazard_max: number
): LimitRow
    return table.freeze({
        hazard_min = hazard_min,
        warning_min = warning_min,
        warning_max = warning_max,
        hazard_max = hazard_max,
    })
end

local UNCHECKED = row(NO_LIMIT, NO_LIMIT, NO_LIMIT, NO_LIMIT)
-- tg's row for every gas with no business in a room.
local DANGEROUS = row(NO_LIMIT, NO_LIMIT, 0.2, 0.5)
-- A body loses air at or under 20 kPa (lib/breathing.luau).
local PRESSURE = row(20, 50, 325, 550)
local TEMPERATURE = row(COLD_HAZARD, COLD_HAZARD + 10, HEAT_HAZARD - 27, HEAT_HAZARD)
local COLD_ROOM_PRESSURE =
    row(ONE_ATMOSPHERE * 0.8, ONE_ATMOSPHERE * 0.9, ONE_ATMOSPHERE * 1.1, ONE_ATMOSPHERE * 1.2)
local COLD_ROOM_TEMPERATURE =
    row(COLD_ROOM_TEMP - 40, COLD_ROOM_TEMP - 20, COLD_ROOM_TEMP + 20, COLD_ROOM_TEMP + 40)
local KITCHEN_TEMPERATURE =
    row(COLD_ROOM_TEMP - 40, COLD_ROOM_TEMP - 20, HEAT_HAZARD - 27, HEAT_HAZARD)

-- Every gas a stock alarm checks, in reading order.
local CHECKED_GASES: { string } = table.freeze({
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
})

local BASE_METRICS: { string } = { "pressure", "temperature" }
for _, key in CHECKED_GASES do
    BASE_METRICS[#BASE_METRICS + 1] = key
end
local BASE_METRIC_SET: { [string]: boolean } = {}
for _, key in BASE_METRICS do
    BASE_METRIC_SET[key] = true
end
table.freeze(BASE_METRICS)
table.freeze(BASE_METRIC_SET)

local GAS_ROWS: { [string]: LimitRow } = {
    -- Suffocation starts under 16 kPa and stale air hurts over 10 kPa
    -- (lib/breathing.luau): tg's own numbers.
    o2 = row(16, 19, NO_LIMIT, NO_LIMIT),
    co2 = row(NO_LIMIT, NO_LIMIT, 5, 10),
    ammonia = DANGEROUS,
    -- A breath of 1 kPa costs 11.8 oxy against the 5 a good breath heals
    -- (substances/chlorine.luau), so it hurts from 0.42 kPa.
    chlorine = row(NO_LIMIT, NO_LIMIT, 0.2, 0.4),
    fluorine = DANGEROUS,
    -- Hurts from 0.01 kPa (substances/petrochemicals/hcn.luau); 0.2 kPa, where
    -- tg would first warn, kills in a few breaths.
    hcn = row(NO_LIMIT, NO_LIMIT, 0.005, 0.01),
    hydrogen = DANGEROUS,
    n2o = DANGEROUS,
    -- Poisons over 0.05 kPa (`TOXIC_MAX_KPA`, lib/breathing.luau).
    plasma = row(NO_LIMIT, NO_LIMIT, 0.025, 0.05),
    tritium = DANGEROUS,
    uf6 = DANGEROUS,
}
table.freeze(GAS_ROWS)

-- Everything a limit may be set on. A gas with no stock row starts unchecked.
local METRICS: { [string]: boolean } = {
    pressure = true,
    temperature = true,
    o2 = true,
    n2 = true,
    co2 = true,
    ammonia = true,
    bromine = true,
    chlorine = true,
    ethane = true,
    ethanol = true,
    fluorine = true,
    hcn = true,
    hydrogen = true,
    iodine = true,
    methane = true,
    n2o = true,
    plasma = true,
    tritium = true,
    uf6 = true,
    water = true,
}
table.freeze(METRICS)

local function mark(value: number, word: string): Bookmark
    return table.freeze({ value = value, label = "lunatic/tfs:ui.air_alarm.mark." .. word })
end

local function scale(
    unit: LimitUnit,
    max: number,
    step: number,
    decimals: number,
    bookmarks: { Bookmark }
): LimitScale
    return table.freeze({
        unit = unit,
        min = 0,
        max = max,
        step = step,
        decimals = decimals,
        bookmarks = table.freeze(bookmarks),
    })
end

local PRESSURE_SCALE = scale("kpa", 1000, 1, 1, {
    mark(20, "harmful"),
    mark(ONE_ATMOSPHERE, "one_atmosphere"),
})
local TEMPERATURE_SCALE = scale("k", 500, 1, 2, {
    mark(COLD_ROOM_TEMP, "cold_room"),
    mark(273.15, "water_freezes"),
    mark(293.15, "room"),
    mark(BODY_TEMP, "body_heat"),
    mark(373.15, "water_boils"),
})
-- A gas a room may hold by the kilopascal, and one it should not hold at all.
local COMMON_GAS_SCALE = scale("kpa", ONE_ATMOSPHERE, 0.5, 2, {})
local TRACE_GAS_SCALE = scale("kpa", 5, 0.05, 3, {})
local SCALES: { [string]: LimitScale } = {
    pressure = PRESSURE_SCALE,
    temperature = TEMPERATURE_SCALE,
    o2 = scale("kpa", ONE_ATMOSPHERE, 0.5, 2, {
        mark(16, "least_breathable"),
        mark(ONE_ATMOSPHERE * 0.21, "normal_air"),
    }),
    n2 = COMMON_GAS_SCALE,
    water = COMMON_GAS_SCALE,
    co2 = scale("kpa", 50, 0.5, 2, { mark(10, "harmful") }),
    ammonia = scale("kpa", 5, 0.05, 3, { mark(1, "harmful") }),
    chlorine = scale("kpa", 5, 0.05, 3, { mark(0.42, "harmful") }),
    hcn = scale("kpa", 0.5, 0.005, 3, { mark(0.01, "harmful") }),
    plasma = scale("kpa", 1, 0.005, 3, { mark(0.05, "harmful") }),
}
table.freeze(SCALES)

local PRESET_BY_ACTION: { [string]: LimitPreset } = {
    preset_standard = "standard",
    preset_cold_room = "cold_room",
    preset_kitchen = "kitchen",
    preset_no_checks = "no_checks",
}
table.freeze(PRESET_BY_ACTION)
air_alarm_limits.PRESET_BY_ACTION = PRESET_BY_ACTION
air_alarm_limits.CHECKED_GASES = CHECKED_GASES

local function bound_of(limit: LimitRow, bound: LimitBound): number
    return if bound == "hazard_min"
        then limit.hazard_min
        elseif bound == "warning_min" then limit.warning_min
        elseif bound == "warning_max" then limit.warning_max
        else limit.hazard_max
end
air_alarm_limits.bound_of = bound_of

-- The one level a value earns, hazard bounds first and every bound inclusive
-- (`air_alarm_thresholds.dm:22-32`).
function air_alarm_limits.check(limit: LimitRow, value: number): AlertLevel
    if limit.hazard_max ~= NO_LIMIT and value >= limit.hazard_max then
        return "hazard"
    elseif limit.hazard_min ~= NO_LIMIT and value <= limit.hazard_min then
        return "hazard"
    elseif limit.warning_max ~= NO_LIMIT and value >= limit.warning_max then
        return "warning"
    elseif limit.warning_min ~= NO_LIMIT and value <= limit.warning_min then
        return "warning"
    end
    return "none"
end

-- What `metric` is judged by under `preset` before an alarm's own changes.
local function stock(metric: string, preset: LimitPreset): LimitRow
    if preset == "no_checks" then
        return UNCHECKED
    elseif metric == "pressure" then
        return if preset == "cold_room" then COLD_ROOM_PRESSURE else PRESSURE
    elseif metric == "temperature" then
        return if preset == "cold_room"
            then COLD_ROOM_TEMPERATURE
            elseif preset == "kitchen" then KITCHEN_TEMPERATURE
            else TEMPERATURE
    end
    return GAS_ROWS[metric] or UNCHECKED
end
air_alarm_limits.stock = stock

function air_alarm_limits.cause_of(metric: string): netmsg.AirCause
    if metric == "pressure" then
        return "pressure"
    elseif metric == "temperature" then
        return "temperature"
    elseif metric == "o2" then
        return "oxygen"
    end
    return "toxic"
end

-- Every metric an alarm shows: the stock ones, then whatever else it was given
-- a limit for, by name.
function air_alarm_limits.metrics(overrides: LimitOverrides): { string }
    local out = table.clone(BASE_METRICS)
    local extra: { string }? = nil
    for key in overrides do
        if not BASE_METRIC_SET[key] then
            if extra then
                extra[#extra + 1] = key
            else
                extra = { key }
            end
        end
    end
    if extra == nil then
        return out
    end
    table.sort(extra)
    return table.move(extra, 1, #extra, #out + 1, out)
end

-- Tile detail orders present gases together with all configured metrics.
function air_alarm_limits.detail_metrics(overrides: LimitOverrides, read: MatterRead): { string }
    local out = table.clone(BASE_METRICS)
    for key in overrides do
        if not BASE_METRIC_SET[key] then
            out[#out + 1] = key
        end
    end
    for key in read.contents do
        if not BASE_METRIC_SET[key] and overrides[key] == nil then
            out[#out + 1] = key
        end
    end
    table.sort(out)
    return out
end

local function build(overrides: LimitOverrides, preset: LimitPreset): LimitSet
    local gases: { GasLimit } = {}
    for _, key in air_alarm_limits.metrics(overrides) do
        local limit = overrides[key] or stock(key, preset)
        if key ~= "pressure" and key ~= "temperature" and limit ~= UNCHECKED then
            gases[#gases + 1] =
                { key = key, cause = air_alarm_limits.cause_of(key), limit = limit }
        end
    end
    return {
        pressure = overrides.pressure or stock("pressure", preset),
        temperature = overrides.temperature or stock("temperature", preset),
        gases = gases,
    }
end

local STOCK_SETS: { [LimitPreset]: LimitSet } = {
    standard = build({}, "standard"),
    cold_room = build({}, "cold_room"),
    kitchen = build({}, "kitchen"),
    no_checks = build({}, "no_checks"),
}
table.freeze(STOCK_SETS)

-- Everything one alarm judges by. An alarm nobody changed shares its preset's.
function air_alarm_limits.set_of(overrides: LimitOverrides, preset: LimitPreset): LimitSet
    if next(overrides) == nil then
        return STOCK_SETS[preset]
    end
    return build(overrides, preset)
end

function air_alarm_limits.scale_of(metric: string): LimitScale
    return SCALES[metric] or TRACE_GAS_SCALE
end

-- A row for no metric here is dropped, so an alarm shows one a metric at most.
function air_alarm_limits.from_entries(entries: { LimitEntry }?): LimitOverrides
    local out: LimitOverrides = {}
    for _, entry in entries or {} do
        if not METRICS[entry.key] then
            continue
        end
        out[entry.key] = {
            hazard_min = entry.hazard_min,
            warning_min = entry.warning_min,
            warning_max = entry.warning_max,
            hazard_max = entry.hazard_max,
        }
    end
    return out
end

function air_alarm_limits.to_entries(overrides: LimitOverrides): { LimitEntry }
    local keys: { string } = {}
    for key in overrides do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    local out: { LimitEntry } = {}
    for _, key in keys do
        local limit = overrides[key]
        out[#out + 1] = {
            key = key,
            hazard_min = limit.hazard_min,
            warning_min = limit.warning_min,
            warning_max = limit.warning_max,
            hazard_max = limit.hazard_max,
        }
    end
    return out
end

local function bound_word(word: string): (LimitBound | "all")?
    if
        word == "hazard_min"
        or word == "warning_min"
        or word == "warning_max"
        or word == "hazard_max"
        or word == "all"
    then
        return word
    end
    return nil
end

-- One bound's number out of a client's text: `off`, or a value the metric's
-- own scale can show. nil for anything else.
local function bound_value(metric: string, word: string): number?
    if word == "off" then
        return NO_LIMIT
    end
    local number = tonumber(word)
    local range = air_alarm_limits.scale_of(metric)
    if number == nil or number ~= number or number < range.min or number > range.max then
        return nil
    end
    return number
end

-- `<metric> <bound|all> <number|off>`, or nil.
function air_alarm_limits.parse_set(raw: string): LimitEdit?
    local metric, word, text =
        string.match(string.lower(raw), "^%s*([%w_]+)%s+([%w_]+)%s+(%S+)%s*$")
    if metric == nil or word == nil or text == nil or not METRICS[metric] then
        return nil
    end
    local bound, value = bound_word(word), bound_value(metric, text)
    if bound == nil or value == nil then
        return nil
    end
    return { kind = "set", metric = metric, bound = bound, value = value }
end

-- `all`, or `<metric> [bound|all]`, or nil.
function air_alarm_limits.parse_reset(raw: string): LimitEdit?
    local metric, word = string.match(string.lower(raw), "^%s*([%w_]+)%s*([%w_]*)%s*$")
    if metric == nil then
        return nil
    end
    local bound = bound_word(if word == nil or word == "" then "all" else word)
    if bound == nil or (metric ~= "all" and not METRICS[metric]) then
        return nil
    end
    return { kind = "reset", metric = metric, bound = bound }
end

-- Whether the bounds that are set never fall: a hazard outside its warning.
function air_alarm_limits.ordered(limit: LimitRow): boolean
    local floor = NO_LIMIT
    for _, bound in air_alarm_limits.BOUNDS do
        local value = bound_of(limit, bound)
        if value ~= NO_LIMIT then
            if value < floor then
                return false
            end
            floor = value
        end
    end
    return true
end

-- `overrides` after `edit`, or why it cannot be made. A row put back to its
-- preset's own numbers is dropped.
function air_alarm_limits.apply(
    overrides: LimitOverrides,
    edit: LimitEdit,
    preset: LimitPreset
): (LimitOverrides?, EditRefusal?)
    if edit.metric == "all" then
        return {}, nil
    end
    local base = stock(edit.metric, preset)
    local now = overrides[edit.metric] or base
    local changed: { [string]: number } = {
        hazard_min = now.hazard_min,
        warning_min = now.warning_min,
        warning_max = now.warning_max,
        hazard_max = now.hazard_max,
    }
    local same = true
    for _, bound in air_alarm_limits.BOUNDS do
        local was = bound_of(base, bound)
        if edit.bound == bound or edit.bound == "all" then
            changed[bound] = if edit.kind == "reset" then was else edit.value or was
        end
        same = same and changed[bound] == was
    end
    local wanted: LimitRow = {
        hazard_min = changed.hazard_min,
        warning_min = changed.warning_min,
        warning_max = changed.warning_max,
        hazard_max = changed.hazard_max,
    }
    if not air_alarm_limits.ordered(wanted) then
        return nil, "order"
    end
    local out = table.clone(overrides)
    out[edit.metric] = if same then nil else wanted
    return out, nil
end

return air_alarm_limits
