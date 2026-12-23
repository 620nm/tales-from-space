-- What one device says to another over the station's network, in one place.
--
-- The engine carries a table between nodes and never reads it (its
-- docs/luau-api/devices.md), so the words are agreed here. Two are spoken:
--
--   * an AIR WARNING: an air alarm saying how bad one cause is in its room,
--     repeated while it stands and dropped by a listener once repeats stop;
--   * a POWER REPORT: how an area power box stands.
--
-- A message carries facts, never a color or an order. Who may be heeded is the
-- listener's to check, from the sender's relation: a payload cannot vouch for
-- its sender.
local guest_plan = require("@lib/guest_plan")

local netmsg = {}

export type AirLevel = "warning" | "hazard" | "clear"
export type AirCause = "pressure" | "oxygen" | "toxic" | "temperature"
-- `clear` ends the warning standing for its own cause and no other.
export type AirWarning = { kind: "air.warning", level: AirLevel, cause: AirCause }

export type PowerReading = {
    percent: number, -- of the store's charge, 0..=100
    charging: boolean,
    low: boolean, -- the circuit runs on stored power
    tripped: boolean,
}
export type PowerReport = {
    kind: "power.report",
    percent: number, -- whole
    charging: boolean,
    low: boolean,
    tripped: boolean,
}

-- The word each payload leads with. A listener drops a kind it does not know.
netmsg.AIR_WARNING = "air.warning" :: "air.warning"
netmsg.POWER_REPORT = "power.report" :: "power.report"

-- How often a sender repeats a standing warning, and how long a listener
-- holds one it stopped hearing: two repeats may be lost.
netmsg.WARNING_REPEAT_SECONDS = 5
netmsg.WARNING_EXPIRY_SECONDS = 12

local LEVELS: { [string]: boolean } = { warning = true, hazard = true, clear = true }
table.freeze(LEVELS)

-- Every cause and how much it matters. A total order: at one level, the higher
-- cause is the one shown. What it looks like is the listener's program.
local IMPORTANCE: { [string]: number } = {
    toxic = 100,
    temperature = 90,
    pressure = 60,
    oxygen = 50,
}
table.freeze(IMPORTANCE)
netmsg.importance = IMPORTANCE

local AIR_WARNING_FIELDS: { [string]: boolean } = { kind = true, level = true, cause = true }
table.freeze(AIR_WARNING_FIELDS)
local POWER_REPORT_FIELDS: { [string]: boolean } =
    { kind = true, percent = true, charging = true, low = true, tripped = true }
table.freeze(POWER_REPORT_FIELDS)

function netmsg.air_warning(level: AirLevel, cause: AirCause): AirWarning
    return { kind = netmsg.AIR_WARNING, level = level, cause = cause }
end

-- The percent is rounded down, so a report says 100 only of a full store.
function netmsg.power_report(reading: PowerReading): PowerReport
    return {
        kind = netmsg.POWER_REPORT,
        percent = math.clamp(reading.percent // 1, 0, 100),
        charging = reading.charging,
        low = reading.low,
        tripped = reading.tripped,
    }
end

-- The air warning in a payload off the network, or nil for anything else: a
-- wrong kind, a missing or unknown word, or one field too many.
function netmsg.read_air_warning(payload: unknown): AirWarning?
    if not guest_plan.fields(payload, AIR_WARNING_FIELDS) then
        return nil
    end
    local message = payload :: { [string]: unknown }
    local level, cause = message.level, message.cause
    if
        message.kind ~= netmsg.AIR_WARNING
        or type(level) ~= "string"
        or not LEVELS[level]
        or type(cause) ~= "string"
        or IMPORTANCE[cause] == nil
    then
        return nil
    end
    -- Both words were just found in the tables that spell their unions.
    return netmsg.air_warning(level :: AirLevel, cause :: AirCause)
end

-- The power report in a payload off the network, or nil for anything else.
function netmsg.read_power_report(payload: unknown): PowerReport?
    if not guest_plan.fields(payload, POWER_REPORT_FIELDS) then
        return nil
    end
    local message = payload :: { [string]: unknown }
    local percent, charging, low, tripped =
        message.percent, message.charging, message.low, message.tripped
    if
        message.kind ~= netmsg.POWER_REPORT
        or not guest_plan.whole(percent, 0, 100)
        or type(charging) ~= "boolean"
        or type(low) ~= "boolean"
        or type(tripped) ~= "boolean"
    then
        return nil
    end
    return {
        kind = netmsg.POWER_REPORT,
        percent = percent :: number,
        charging = charging,
        low = low,
        tripped = tripped,
    }
end

-- Whether `a` is shown over `b`: a hazard before a warning, then the more
-- important cause.
local function outranks(a: AirWarning, b: AirWarning): boolean
    if a.level ~= b.level then
        return a.level == "hazard"
    end
    return IMPORTANCE[a.cause] > IMPORTANCE[b.cause]
end

-- The one warning of `standing` to show, nil when none stands.
function netmsg.worst(standing: { AirWarning }): AirWarning?
    local worst: AirWarning? = nil
    for _, warning in standing do
        if warning.level ~= "clear" and (worst == nil or outranks(warning, worst)) then
            worst = warning
        end
    end
    return worst
end

return netmsg
