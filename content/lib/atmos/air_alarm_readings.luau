-- What the air under an air alarm's fixtures amounts to: one judgment a tile
-- against the alarm's limits, the worst of them all, and the plain rows its
-- guest program is handed. Pure: a caller brings each `MatterRead`.
local guest_plan = require("@lib/guest_plan")
local limits = require("@lib/atmos/air_alarm_limits")
local netmsg = require("@lib/netmsg")

local air_alarm_readings = {}

export type StandingLevel = "warning" | "hazard"
-- The causes standing, each at its worst. A cause that reads well is absent.
export type Causes = { [netmsg.AirCause]: StandingLevel }
export type Answer = { causes: Causes, firelocks: DoorMotion? }

-- One tile, or many merged: the causes, and which hazards the alarm speaks of.
export type Judgment = {
    causes: Causes,
    thin: boolean,
    dense: boolean,
    cold: boolean,
    hot: boolean,
}

-- One fixture and the air on its tile, for the handler that read it.
export type Sample = {
    entity: Handle,
    mac: string,
    class: string,
    pressure_kpa: number,
    temp_k: number,
    judgment: Judgment,
}

-- A row of the program's `readings`: one cause standing at one fixture, or one
-- fixture that reads well, with no cause.
export type Reading = {
    mac: string,
    class: string,
    level: limits.AlertLevel,
    cause: netmsg.AirCause?,
    kPa: number,
    K: number,
}

-- A row of the program's `limits`. A bound that checks nothing is absent.
export type GuestLimit = {
    metric: string,
    cause: netmsg.AirCause,
    hazard_min: number?,
    warning_min: number?,
    warning_max: number?,
    hazard_max: number?,
}

export type GasDetail = {
    key: string,
    partial_kpa: number,
    share: number,
    alert: limits.AlertLevel,
}
-- One tile in full, for the panel.
export type TileDetail = {
    pressure_kpa: number,
    temp_k: number,
    pressure_alert: limits.AlertLevel,
    temp_alert: limits.AlertLevel,
    gases: { GasDetail },
}

-- The rows a program is handed at most. A run's inputs are capped at 16 KiB
-- (the engine's docs/luau-api/disl.md) and logged with it.
air_alarm_readings.MAX_READINGS = 24

local CAUSES: { netmsg.AirCause } =
    table.freeze({ "toxic", "temperature", "pressure", "oxygen" } :: { netmsg.AirCause })
-- Every cause, most important first (`netmsg.importance`).
air_alarm_readings.CAUSES = CAUSES
local ANSWER_FIELDS: { [string]: boolean } =
    { toxic = true, temperature = true, pressure = true, oxygen = true, firelocks = true }
table.freeze(ANSWER_FIELDS)

local WARN = "lunatic/tfs:lib.air_alarm.warn_"
-- What the alarm says aloud of a hazard (`_air_alarm.dm:602-624`). tg says
-- nothing of gas; the last two are this pack's.
local WARNING_KEYS: { [string]: string } = {
    low_pressure_low_temp = WARN .. "low_pressure_low_temp",
    low_pressure_high_temp = WARN .. "low_pressure_high_temp",
    high_pressure_high_temp = WARN .. "high_pressure_high_temp",
    high_pressure_low_temp = WARN .. "high_pressure_low_temp",
    low_pressure = WARN .. "low_pressure",
    high_pressure = WARN .. "high_pressure",
    low_temp = WARN .. "low_temp",
    high_temp = WARN .. "high_temp",
    toxic = WARN .. "toxic_gas",
    oxygen = WARN .. "low_oxygen",
}
table.freeze(WARNING_KEYS)
air_alarm_readings.WARNING_KEYS = WARNING_KEYS

local function raise(causes: Causes, cause: netmsg.AirCause, level: limits.AlertLevel): ()
    if level ~= "none" and causes[cause] ~= "hazard" then
        causes[cause] = level
    end
end

local function gas_moles(read: MatterRead): number
    local total = 0
    for _, phases in read.contents do
        total += phases.gas or 0
    end
    return total
end

function air_alarm_readings.calm(): Judgment
    return { causes = {}, thin = false, dense = false, cold = false, hot = false }
end

-- One tile against `set`. Shares are of the gas alone, so a puddle dilutes
-- nothing (`_air_alarm.dm:573-637`). A tile holding no gas has no temperature
-- worth a word, and no oxygen.
function air_alarm_readings.judge(set: limits.LimitSet, read: MatterRead): Judgment
    local out = air_alarm_readings.calm()
    local causes = out.causes
    local contents, pressure_kpa, total = read.contents, read.pressure_kpa, gas_moles(read)

    local pressure = limits.check(set.pressure, pressure_kpa)
    raise(causes, "pressure", pressure)
    if pressure == "hazard" then
        out.thin = pressure_kpa <= set.pressure.hazard_min
        out.dense = not out.thin
    end
    if total > 0 then
        local temp_k = read.temp_k
        local temperature = limits.check(set.temperature, temp_k)
        raise(causes, "temperature", temperature)
        if temperature == "hazard" then
            out.cold = temp_k <= set.temperature.hazard_min
            out.hot = not out.cold
        end
    end
    for _, gas in set.gases do
        local phases = contents[gas.key]
        local moles = if phases ~= nil then phases.gas or 0 else 0
        local partial_kpa = if moles > 0 then pressure_kpa * moles / total else 0
        raise(causes, gas.cause, limits.check(gas.limit, partial_kpa))
    end
    return out
end

-- Adds one tile to the worst so far.
function air_alarm_readings.merge(worst: Judgment, tile: Judgment): ()
    for cause, level in tile.causes do
        raise(worst.causes, cause, level)
    end
    worst.thin = worst.thin or tile.thin
    worst.dense = worst.dense or tile.dense
    worst.cold = worst.cold or tile.cold
    worst.hot = worst.hot or tile.hot
end

function air_alarm_readings.danger(causes: Causes): limits.AlertLevel
    local worst: limits.AlertLevel = "none"
    for _, level in causes do
        if level == "hazard" then
            return "hazard"
        end
        worst = level
    end
    return worst
end

-- The one line the alarm says aloud, nil unless something is a hazard: gas
-- first, then tg's own order, then air with nothing in it to breathe.
function air_alarm_readings.warning_key(worst: Judgment): string?
    if worst.causes.toxic == "hazard" then
        return WARNING_KEYS.toxic
    elseif worst.thin then
        return if worst.cold
            then WARNING_KEYS.low_pressure_low_temp
            elseif worst.hot then WARNING_KEYS.low_pressure_high_temp
            else WARNING_KEYS.low_pressure
    elseif worst.dense then
        return if worst.hot
            then WARNING_KEYS.high_pressure_high_temp
            elseif worst.cold then WARNING_KEYS.high_pressure_low_temp
            else WARNING_KEYS.high_pressure
    elseif worst.cold then
        return WARNING_KEYS.low_temp
    elseif worst.hot then
        return WARNING_KEYS.high_temp
    elseif worst.causes.oxygen == "hazard" then
        return WARNING_KEYS.oxygen
    end
    return nil
end

-- What stands and where, in one string: equal while nothing changed.
function air_alarm_readings.signature(samples: { Sample }, manual: boolean): string
    local parts: { string } = { if manual then "manual" else "" }
    for _, sample in samples do
        for _, cause in CAUSES do
            local level = sample.judgment.causes[cause]
            if level ~= nil then
                parts[#parts + 1] = sample.mac .. cause .. level
            end
        end
    end
    return table.concat(parts, " ")
end

-- The program's `readings`: hazards, then warnings, then what reads well, each
-- in cause order. A crowded room is cut to `MAX_READINGS`, but never the worst
-- row of a cause that stands.
function air_alarm_readings.rows(samples: { Sample }): { Reading }
    local sorted: { Reading } = {}
    local function add(sample: Sample, level: limits.AlertLevel, cause: netmsg.AirCause?): ()
        sorted[#sorted + 1] = {
            mac = sample.mac,
            class = sample.class,
            level = level,
            cause = cause,
            kPa = sample.pressure_kpa,
            K = sample.temp_k,
        }
    end
    for _, level in { "hazard", "warning" } :: { StandingLevel } do
        for _, cause in CAUSES do
            for _, sample in samples do
                if sample.judgment.causes[cause] == level then
                    add(sample, level, cause)
                end
            end
        end
    end
    for _, sample in samples do
        if next(sample.judgment.causes) == nil then
            add(sample, "none", nil)
        end
    end

    local first_of: { [string]: number } = {}
    local owed = 0
    for index, reading in sorted do
        local cause = reading.cause
        if cause ~= nil and first_of[cause] == nil then
            first_of[cause] = index
            owed += 1
        end
    end
    local out: { Reading } = {}
    for index, reading in sorted do
        local first = reading.cause ~= nil and first_of[reading.cause] == index
        if first then
            owed -= 1
        end
        if first or #out + owed < air_alarm_readings.MAX_READINGS then
            out[#out + 1] = reading
        end
    end
    return out
end

local function bound(value: number): number?
    return if value == limits.NO_LIMIT then nil else value
end

-- The program's `limits`: every metric the alarm checks.
function air_alarm_readings.guest_limits(set: limits.LimitSet): { GuestLimit }
    local out: { GuestLimit } = {}
    local function add(metric: string, limit: limits.LimitRow): ()
        out[#out + 1] = {
            metric = metric,
            cause = limits.cause_of(metric),
            hazard_min = bound(limit.hazard_min),
            warning_min = bound(limit.warning_min),
            warning_max = bound(limit.warning_max),
            hazard_max = bound(limit.hazard_max),
        }
    end
    add("pressure", set.pressure)
    add("temperature", set.temperature)
    for _, gas in set.gases do
        add(gas.key, gas.limit)
    end
    return out
end

-- Validate the entire answer before admitting either warnings or motion.
function air_alarm_readings.read_answer(value: unknown): Answer?
    if value == nil then
        return { causes = {} }
    elseif not guest_plan.fields(value, ANSWER_FIELDS) then
        return nil
    end
    local fields = value :: { [string]: unknown }
    local order = fields.firelocks
    if order ~= nil and order ~= "open" and order ~= "close" then
        return nil
    end
    local out: Causes = {}
    for _, cause in CAUSES do
        local level = fields[cause]
        if level == "warning" or level == "hazard" then
            out[cause] = level
        elseif level ~= nil then
            return nil
        end
    end
    return { causes = out, firelocks = order }
end

-- One tile in full: every gas in it, and every checked one that is wrong.
function air_alarm_readings.detail(
    set: limits.LimitSet,
    overrides: limits.LimitOverrides,
    read: MatterRead
): TileDetail
    local total = gas_moles(read)
    local checked: { [string]: limits.LimitRow } = {}
    for _, gas in set.gases do
        checked[gas.key] = gas.limit
    end
    local keys = limits.metrics(overrides)
    for key in read.contents do
        if table.find(keys, key) == nil then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    local gases: { GasDetail } = {}
    for _, key in keys do
        if key == "pressure" or key == "temperature" then
            continue
        end
        local phases = read.contents[key]
        local moles = if phases ~= nil then phases.gas or 0 else 0
        local share = if moles > 0 then moles / total else 0
        local partial_kpa = read.pressure_kpa * share
        local limit = checked[key]
        local alert: limits.AlertLevel = if limit ~= nil
            then limits.check(limit, partial_kpa)
            else "none"
        if moles > 0 or alert ~= "none" or key == "o2" or key == "co2" then
            gases[#gases + 1] =
                { key = key, partial_kpa = partial_kpa, share = share, alert = alert }
        end
    end
    return {
        pressure_kpa = read.pressure_kpa,
        temp_k = read.temp_k,
        pressure_alert = limits.check(set.pressure, read.pressure_kpa),
        temp_alert = if total > 0
            then limits.check(set.temperature, read.temp_k)
            else "none",
        gases = gases,
    }
end

return air_alarm_readings
