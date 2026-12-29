-- Pure thermal, power, and LED evaluation rules for socketed Research Servers.
-- Constants are tuned here; global department and signal hexes live in
-- content/lib/colors/palette.luau.
local palette = require("@lib/colors/palette")

local server_state = {}

export type SinkKind = "none" | "room" | "pipe"

export type ServerReading = {
    read dept: string,
    read clock: number,
    read on: boolean,
    read temp_k: number,
    read tripped: boolean,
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

local FIELD_DEPT = "lunatic/tfs:srv_dept"
local FIELD_CLOCK = "lunatic/tfs:srv_clock"
local FIELD_ON = "lunatic/tfs:srv_on"
local FIELD_TEMP_K = "lunatic/tfs:srv_temp_k"
local FIELD_TRIPPED = "lunatic/tfs:srv_tripped"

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
server_state.FIELD_DEPT = FIELD_DEPT
server_state.FIELD_CLOCK = FIELD_CLOCK
server_state.FIELD_ON = FIELD_ON
server_state.FIELD_TEMP_K = FIELD_TEMP_K
server_state.FIELD_TRIPPED = FIELD_TRIPPED

function server_state.clamp_clock(value: number): number
    local rounded = (value + 0.5) // 1
    if rounded < MIN_CLOCK_PCT then
        return MIN_CLOCK_PCT
    elseif rounded > MAX_CLOCK_PCT then
        return MAX_CLOCK_PCT
    end
    return rounded
end

function server_state.read_server(item: Handle): ServerReading
    local raw_dept = sim.field.get(item, FIELD_DEPT)
    local dept = if type(raw_dept) == "string" and palette.is_department(raw_dept)
        then raw_dept
        else "generic"
    local raw_clock = sim.field.get(item, FIELD_CLOCK)
    local clock = if type(raw_clock) == "number"
        then server_state.clamp_clock(raw_clock)
        else 100
    local raw_on = sim.field.get(item, FIELD_ON)
    local on = if type(raw_on) == "boolean" then raw_on else true
    local raw_temp = sim.field.get(item, FIELD_TEMP_K)
    local temp_k = if type(raw_temp) == "number" then raw_temp else AMBIENT_INIT_K
    local raw_tripped = sim.field.get(item, FIELD_TRIPPED)
    local tripped = raw_tripped == true
    return {
        dept = dept,
        clock = clock,
        on = on,
        temp_k = temp_k,
        tripped = tripped,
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
