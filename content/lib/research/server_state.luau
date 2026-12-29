-- Pure thermal, power, LED, department-currency mapping, and point-generation
-- rules for socketed Research Servers. Constants are tuned here; global
-- department and signal hexes live in content/lib/colors/palette.luau.
local palette = require("@lib/colors/palette")
local tree = require("@lib/research/tree")

local server_state = {}

export type SinkKind = "none" | "room" | "pipe"

export type ServerReading = {
    read dept: string,
    read clock: number,
    read on: boolean,
    read temp_k: number,
    read tripped: boolean,
    read ai_share: number,
    read last_changer: string,
    read fraction: number,
    read ai_fraction: number,
}

export type PointStep = {
    read station_whole: number,
    read ai_whole: number,
    read station_fraction: number,
    read ai_fraction: number,
}

export type LedSpec = {
    read hex: string,
    read blink: boolean,
}

export type SinkChoice = {
    read kind: SinkKind,
    read owner: (MatterOwner | Handle)?,
    read reading: MatterRead?,
    read ua_w_per_k: number,
    read joules: number,
}

export type ServerEvaluation = {
    read thermal_cap: number,
    read effective_pct: number,
    read requested_w: number,
    read delivered_w: number,
    read heat_throttled: boolean,
    read power_throttled: boolean,
    read led: LedSpec?,
}

local NOMINAL_W = 2000.0
local MIN_CLOCK_PCT = 50
local MAX_CLOCK_PCT = 150
local THROTTLE_START_C = 90.0
local WARN_RED_C = 110.0
local TRIP_C = 120.0
local T0_K = 273.15
local AMBIENT_INIT_K = 293.15
local HEAT_CAPACITY_J_PER_K = 4000.0
local ROOM_UA_W_PER_K = 60.0
local PIPE_UA_W_PER_K = 120.0
local MIN_SINK_MOLES = 1e-9
local MIN_SINK_HEAT_CAPACITY = 1e-6

local MIN_AI_SHARE_PCT = 0
local MAX_AI_SHARE_PCT = 100
local MAX_CHANGER_BYTES = 64
local ROUND_SECONDS = 2.0
-- Base output at 100% effective clock on a general blade: 0.25 pts/s
-- (0.5 pts per 2 s deposit round); specialized blades earn 1.5x (0.375 pts/s,
-- 0.75 pts per 2 s round). Both are exact binary fractions in IEEE-754 float64.
local BASE_POINTS_PER_SECOND = 0.25
local SPECIALIZED_MULTIPLIER = 1.5
local CARRY_EPSILON = 1e-9

local FIELD_DEPT = "lunatic/tfs:srv_dept"
local FIELD_CLOCK = "lunatic/tfs:srv_clock"
local FIELD_ON = "lunatic/tfs:srv_on"
local FIELD_TEMP_K = "lunatic/tfs:srv_temp_k"
local FIELD_TRIPPED = "lunatic/tfs:srv_tripped"
local FIELD_AI_SHARE = "lunatic/tfs:srv_ai_share"
local FIELD_LAST_CHANGER = "lunatic/tfs:srv_last_changer"
local FIELD_FRACTION = "lunatic/tfs:srv_fraction"
local FIELD_AI_FRACTION = "lunatic/tfs:srv_ai_fraction"

local SERVER_FIELDS: { string } = {
    FIELD_DEPT,
    FIELD_CLOCK,
    FIELD_ON,
    FIELD_TEMP_K,
    FIELD_TRIPPED,
    FIELD_AI_SHARE,
    FIELD_LAST_CHANGER,
    FIELD_FRACTION,
    FIELD_AI_FRACTION,
}
table.freeze(SERVER_FIELDS)

local DEPT_TO_RESEARCH_DEPT: { [string]: tree.DepartmentKey } = {
    generic = "general" :: tree.DepartmentKey,
    engineering = "engineering" :: tree.DepartmentKey,
    medical = "medical" :: tree.DepartmentKey,
    security = "security" :: tree.DepartmentKey,
    cargo = "supply" :: tree.DepartmentKey,
    science = "science" :: tree.DepartmentKey,
    service = "general" :: tree.DepartmentKey,
    ai = "general" :: tree.DepartmentKey,
}
table.freeze(DEPT_TO_RESEARCH_DEPT)

server_state.NOMINAL_W = NOMINAL_W
server_state.MIN_CLOCK_PCT = MIN_CLOCK_PCT
server_state.MAX_CLOCK_PCT = MAX_CLOCK_PCT
server_state.THROTTLE_START_C = THROTTLE_START_C
server_state.WARN_RED_C = WARN_RED_C
server_state.TRIP_C = TRIP_C
server_state.T0_K = T0_K
server_state.AMBIENT_INIT_K = AMBIENT_INIT_K
server_state.HEAT_CAPACITY_J_PER_K = HEAT_CAPACITY_J_PER_K
server_state.ROOM_UA_W_PER_K = ROOM_UA_W_PER_K
server_state.PIPE_UA_W_PER_K = PIPE_UA_W_PER_K
server_state.MIN_AI_SHARE_PCT = MIN_AI_SHARE_PCT
server_state.MAX_AI_SHARE_PCT = MAX_AI_SHARE_PCT
server_state.MAX_CHANGER_BYTES = MAX_CHANGER_BYTES
server_state.ROUND_SECONDS = ROUND_SECONDS
server_state.BASE_POINTS_PER_SECOND = BASE_POINTS_PER_SECOND
server_state.SPECIALIZED_MULTIPLIER = SPECIALIZED_MULTIPLIER
server_state.FIELD_DEPT = FIELD_DEPT
server_state.FIELD_CLOCK = FIELD_CLOCK
server_state.FIELD_ON = FIELD_ON
server_state.FIELD_TEMP_K = FIELD_TEMP_K
server_state.FIELD_TRIPPED = FIELD_TRIPPED
server_state.FIELD_AI_SHARE = FIELD_AI_SHARE
server_state.FIELD_LAST_CHANGER = FIELD_LAST_CHANGER
server_state.FIELD_FRACTION = FIELD_FRACTION
server_state.FIELD_AI_FRACTION = FIELD_AI_FRACTION

local function truncate_utf8(text: string, max_bytes: number): string
    if #text <= max_bytes then
        return text
    end
    local len = max_bytes
    while len > 0 do
        local byte = string.byte(text, len + 1)
        if byte == nil or byte < 128 or byte >= 192 then
            break
        end
        len -= 1
    end
    return string.sub(text, 1, len)
end

function server_state.clamp_clock(value: number): number
    local rounded = (value + 0.5) // 1
    if rounded < MIN_CLOCK_PCT then
        return MIN_CLOCK_PCT
    elseif rounded > MAX_CLOCK_PCT then
        return MAX_CLOCK_PCT
    end
    return rounded
end

function server_state.clamp_ai_share(value: number): number
    if value ~= value or value == math.huge or value == -math.huge then
        return MIN_AI_SHARE_PCT
    end
    local rounded = (value + 0.5) // 1
    if rounded < MIN_AI_SHARE_PCT then
        return MIN_AI_SHARE_PCT
    elseif rounded > MAX_AI_SHARE_PCT then
        return MAX_AI_SHARE_PCT
    end
    return rounded
end

function server_state.sanitize_changer(raw: string?): string
    if type(raw) ~= "string" then
        return ""
    end
    local text = raw :: string
    if #text == 0 then
        return ""
    end
    return truncate_utf8(text, MAX_CHANGER_BYTES)
end

function server_state.research_department(blade_dept: string): tree.DepartmentKey
    local resolved = palette.resolve_department(blade_dept)
    local mapped = DEPT_TO_RESEARCH_DEPT[resolved]
    if mapped ~= nil then
        return mapped
    end
    return "general" :: tree.DepartmentKey
end

function server_state.currency_id_for_dept(blade_dept: string): string
    local research_dept = server_state.research_department(blade_dept)
    return tree.currency_id(research_dept) or tree.CURRENCY_IDS.general
end

function server_state.is_specialized(blade_dept: string): boolean
    return server_state.research_department(blade_dept) ~= "general"
end

function server_state.dept_multiplier(blade_dept: string): number
    if server_state.is_specialized(blade_dept) then
        return SPECIALIZED_MULTIPLIER
    end
    return 1.0
end

function server_state.points_per_second(blade_dept: string, effective_pct: number): number
    if effective_pct <= 0.0 then
        return 0.0
    end
    return BASE_POINTS_PER_SECOND
        * server_state.dept_multiplier(blade_dept)
        * (effective_pct / 100.0)
end

-- Accumulate fractional points for one blade across passes, routing `ai_share`
-- to the AI bucket only when an AI is on the network (otherwise 100% goes to
-- the station, including any carried AI remainder). When `flush` is true,
-- extract exact whole integers and keep fractional remainders on the blade.
function server_state.accumulate_points(
    station_fraction: number,
    ai_fraction: number,
    earned: number,
    ai_share: number,
    ai_present: boolean,
    flush: boolean
): PointStep
    local next_station = if station_fraction > 0.0 then station_fraction else 0.0
    local next_ai = if ai_fraction > 0.0 then ai_fraction else 0.0
    local share = if ai_present then server_state.clamp_ai_share(ai_share) else 0
    if not ai_present and next_ai > 0.0 then
        next_station += next_ai
        next_ai = 0.0
    end
    if earned > 0.0 then
        if share <= 0 then
            next_station += earned
        elseif share >= MAX_AI_SHARE_PCT then
            next_ai += earned
        else
            local ai_part = earned * (share / 100.0)
            next_ai += ai_part
            next_station += earned - ai_part
        end
    end
    local station_whole = 0
    local ai_whole = 0
    if flush then
        if next_station + CARRY_EPSILON >= 1.0 then
            station_whole = (next_station + CARRY_EPSILON) // 1
            next_station -= station_whole
            if next_station < CARRY_EPSILON then
                next_station = 0.0
            end
        end
        if next_ai + CARRY_EPSILON >= 1.0 then
            ai_whole = (next_ai + CARRY_EPSILON) // 1
            next_ai -= ai_whole
            if next_ai < CARRY_EPSILON then
                next_ai = 0.0
            end
        end
    end
    return {
        station_whole = station_whole,
        ai_whole = ai_whole,
        station_fraction = next_station,
        ai_fraction = next_ai,
    }
end

function server_state.read_server(item: Handle): ServerReading
    local fields = sim.field.read(item, SERVER_FIELDS)
    local raw_dept = fields[FIELD_DEPT]
    local dept = if type(raw_dept) == "string" and palette.is_department(raw_dept)
        then raw_dept
        else "generic"
    local raw_clock = fields[FIELD_CLOCK]
    local clock = if type(raw_clock) == "number"
        then server_state.clamp_clock(raw_clock)
        else 100
    local raw_on = fields[FIELD_ON]
    local on = if type(raw_on) == "boolean" then raw_on else true
    local raw_temp = fields[FIELD_TEMP_K]
    local temp_k = if type(raw_temp) == "number" then raw_temp else AMBIENT_INIT_K
    local raw_tripped = fields[FIELD_TRIPPED]
    local tripped = raw_tripped == true
    local raw_ai_share = fields[FIELD_AI_SHARE]
    local ai_share = if type(raw_ai_share) == "number"
        then server_state.clamp_ai_share(raw_ai_share)
        else 0
    local raw_changer = fields[FIELD_LAST_CHANGER]
    local last_changer = if type(raw_changer) == "string"
        then server_state.sanitize_changer(raw_changer)
        else ""
    local raw_fraction = fields[FIELD_FRACTION]
    local fraction = if type(raw_fraction) == "number" and raw_fraction > 0.0
        then raw_fraction
        else 0.0
    local raw_ai_fraction = fields[FIELD_AI_FRACTION]
    local ai_fraction = if type(raw_ai_fraction) == "number" and raw_ai_fraction > 0.0
        then raw_ai_fraction
        else 0.0
    return {
        dept = dept,
        clock = clock,
        on = on,
        temp_k = temp_k,
        tripped = tripped,
        ai_share = ai_share,
        last_changer = last_changer,
        fraction = fraction,
        ai_fraction = ai_fraction,
    }
end

function server_state.temp_c(temp_k: number): number
    return temp_k - T0_K
end

-- Below 90 C there is no thermal cap (allows up to 150% overclock).
-- Between 90 C and 120 C, the cap ramps linearly from 100% down to 50%.
function server_state.thermal_cap_pct(temp_c: number): number
    if temp_c < THROTTLE_START_C then
        return MAX_CLOCK_PCT
    elseif temp_c >= TRIP_C then
        return MIN_CLOCK_PCT
    end
    local span = TRIP_C - THROTTLE_START_C
    local fraction = (temp_c - THROTTLE_START_C) / span
    return 100.0 - (100.0 - MIN_CLOCK_PCT) * fraction
end

function server_state.has_matter(sink: MatterRead?): boolean
    return sink ~= nil
        and sink.moles > MIN_SINK_MOLES
        and sink.heat_capacity_j_per_k > MIN_SINK_HEAT_CAPACITY
end

-- Joules transferred from a server at `temp_k` into `sink` over `dt` seconds.
-- Vacuum (`moles <= 1e-9`) and empty mixtures return 0 regardless of temp_k.
function server_state.sink_transfer_j(
    temp_k: number,
    sink: MatterRead?,
    ua_w_per_k: number,
    dt: number
): number
    if sink == nil or not server_state.has_matter(sink) then
        return 0.0
    end
    local delta_k = temp_k - sink.temp_k
    if delta_k <= 0.0 then
        return 0.0
    end
    local raw_j = ua_w_per_k * delta_k * dt
    local c_sink = sink.heat_capacity_j_per_k
    local eq_cap_j = (HEAT_CAPACITY_J_PER_K * c_sink) / (HEAT_CAPACITY_J_PER_K + c_sink) * delta_k
    if raw_j > eq_cap_j then
        return eq_cap_j
    end
    return raw_j
end

-- Pick the valid sink (room or pipe) that heat flows into more easily based
-- on relative temperature; ties favor the piped sink.
function server_state.choose_sink(
    temp_k: number,
    room_owner: (MatterOwner | Handle)?,
    room_read: MatterRead?,
    pipe_owner: (MatterOwner | Handle)?,
    pipe_read: MatterRead?,
    dt: number
): SinkChoice
    local room_j = if room_owner ~= nil
        then server_state.sink_transfer_j(temp_k, room_read, ROOM_UA_W_PER_K, dt)
        else 0.0
    local pipe_j = if pipe_owner ~= nil
        then server_state.sink_transfer_j(temp_k, pipe_read, PIPE_UA_W_PER_K, dt)
        else 0.0
    if pipe_j <= 0.0 and room_j <= 0.0 then
        return {
            kind = "none",
            owner = nil,
            reading = nil,
            ua_w_per_k = 0.0,
            joules = 0.0,
        }
    end
    if pipe_j > 0.0 and room_j > 0.0 and pipe_read ~= nil and room_read ~= nil then
        if pipe_read.temp_k <= room_read.temp_k then
            return {
                kind = "pipe",
                owner = pipe_owner,
                reading = pipe_read,
                ua_w_per_k = PIPE_UA_W_PER_K,
                joules = pipe_j,
            }
        end
        return {
            kind = "room",
            owner = room_owner,
            reading = room_read,
            ua_w_per_k = ROOM_UA_W_PER_K,
            joules = room_j,
        }
    elseif pipe_j > 0.0 then
        return {
            kind = "pipe",
            owner = pipe_owner,
            reading = pipe_read,
            ua_w_per_k = PIPE_UA_W_PER_K,
            joules = pipe_j,
        }
    end
    return {
        kind = "room",
        owner = room_owner,
        reading = room_read,
        ua_w_per_k = ROOM_UA_W_PER_K,
        joules = room_j,
    }
end

function server_state.evaluate_led(
    reading: ServerReading,
    effective_pct: number,
    power_sat: number,
    thermal_cap: number,
    rack_powered: boolean
): LedSpec?
    if not rack_powered then
        return nil
    end
    if reading.tripped then
        return { hex = palette.signals.red, blink = true }
    end
    if not reading.on then
        return nil
    end
    local temp_c = reading.temp_k - T0_K
    if temp_c >= WARN_RED_C then
        return { hex = palette.signals.red, blink = false }
    end
    local power_throttled = power_sat < 0.999
    local heat_throttled = thermal_cap < reading.clock
    if effective_pct < 99.999 then
        return {
            hex = palette.signals.yellow,
            blink = power_throttled or heat_throttled,
        }
    elseif effective_pct > 100.001 then
        if power_throttled or heat_throttled then
            return { hex = palette.signals.yellow, blink = true }
        end
        return { hex = palette.signals.cyan, blink = false }
    end
    return { hex = palette.signals.green, blink = false }
end

function server_state.evaluate(
    reading: ServerReading,
    power_sat: number,
    rack_powered: boolean
): ServerEvaluation
    local thermal_cap = server_state.thermal_cap_pct(reading.temp_k - T0_K)
    local active = reading.on and not reading.tripped
    local capped_clock = if reading.clock < thermal_cap then reading.clock else thermal_cap
    local requested_w = if active then NOMINAL_W * (capped_clock / 100.0) else 0.0
    local effective_pct = if active and rack_powered then capped_clock * power_sat else 0.0
    local delivered_w = if active and rack_powered then requested_w * power_sat else 0.0
    local led = server_state.evaluate_led(reading, effective_pct, power_sat, thermal_cap, rack_powered)
    return {
        thermal_cap = thermal_cap,
        effective_pct = effective_pct,
        requested_w = requested_w,
        delivered_w = delivered_w,
        heat_throttled = active and thermal_cap < reading.clock,
        power_throttled = active and power_sat < 0.999,
        led = led,
    }
end

return table.freeze(server_state)
