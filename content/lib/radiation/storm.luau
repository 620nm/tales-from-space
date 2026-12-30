-- Radiation storm lifecycle: coordinates warning, ramp-in, peak, ramp-down,
-- and all-clear phases over round-scoped timers, broadcasts keyed crew notices,
-- updates public `status_display` signs across the target map, and registers
-- the staff `lunatic/tfs:radiation_storm_cycle` action.
--
-- Timing defaults follow tgstation (`code/datums/weather/weather_types/radiation_storm.dm:7-17`):
-- 40 s telegraph warning, 10 s linear ramp-in, 90 s peak (middle of 1-2.5 min),
-- and 10 s linear ramp-down before all-clear.

local storm = {}

export type StormPhase = "warning" | "ramp" | "peak" | "ramp_down" | "clear"
export type StormRefusal = "no_map" | "invalid_timing" | "weather_refused"

export type StormOptions = {
    warning_s: number?,
    ramp_s: number?,
    peak_s: number?,
    clear_s: number?,
}

type SkyLightSnapshot = {
    color: string,
    intensity: number,
}

type StormCycleRecord = {
    selector: string?,
    next_phase: StormPhase,
    remaining_s: number,
    due_tick: number?,
    warning_s: number,
    ramp_s: number,
    peak_s: number,
    clear_s: number,
    restore_sky_light: SkyLightSnapshot,
    restore_radiation: { [string]: number },
}

type StaffResult = boolean | { refused: string }

storm.PHASE_TIMER = "lunatic/tfs:radiation_storm_phase"
storm.STAFF_ACTION_ID = "lunatic/tfs:radiation_storm_cycle"
storm.STORM_PRESET = "radiation_storm"

storm.DEFAULT_WARNING_SECONDS = 40.0
storm.DEFAULT_RAMP_SECONDS = 10.0
storm.DEFAULT_PEAK_SECONDS = 90.0
storm.DEFAULT_CLEAR_SECONDS = 10.0

local MAX_PHASE_SECONDS = 3600.0
local MIN_TIMER_SECONDS = 0.05
local MAX_PHASE_STEPS = 5
local MAX_SEGMENT_HALVINGS = 24

local AUDIENCE = "lunatic/tfs:round"
local STATUS_DISPLAY_PROTOTYPE = "status_display"
local DISPLAY_LINE1_FIELD = "lunatic/tfs:display_line1"
local DISPLAY_LINE2_FIELD = "lunatic/tfs:display_line2"
local DISPLAY_PAGE_SIZE = 64
local MAX_DISPLAY_PAGES = 32

-- Public status_display signs render uppercase ASCII <= 40 characters
-- (`content/fixtures/status_display.luau`).
local DISPLAY_TITLE = "RADIATION STORM"
local DISPLAY_WARNING_LINE2 = "SEEK SHELTER"
local DISPLAY_ACTIVE_LINE2 = "STORM IN PROGRESS"

local DEFAULT_CLEAR_SKY_LIGHT: SkyLightSnapshot = {
    color = "#FFFFFF",
    intensity = 1.0,
}

local STORM_RADIATION_KINDS: { string } = table.freeze({
    "gamma",
    "beta",
})

local MSG_WARNING = "lunatic/tfs:lib.radiation.storm.warning"
local MSG_ONSET = "lunatic/tfs:lib.radiation.storm.onset"
local MSG_ALL_CLEAR = "lunatic/tfs:lib.radiation.storm.all_clear"

local STAFF_NO_MAP = "lunatic/tfs:staff.weather_no_map"
local STAFF_BAD_TIMING = "lunatic/tfs:staff.radiation_storm_bad_timing"
local STAFF_WEATHER_REFUSED = "lunatic/tfs:staff.weather_refused"

local registered = false

-- Per-map pure cycle schedules and pre-storm sky snapshots; cleared on round
-- boundaries (`round.bootstrap`, `round.end`). Holds no entity handles.
local active_cycles: { [string]: StormCycleRecord } = {}

local function resolve_duration(raw: unknown, fallback: number): (number?, boolean)
    if raw == nil then
        return fallback, true
    end
    if type(raw) ~= "number" then
        return nil, false
    end
    if raw ~= raw or raw < 0.0 or raw > MAX_PHASE_SECONDS then
        return nil, false
    end
    return raw, true
end

local function over_options(seconds: number): WeatherSetOptions?
    if seconds > 0.0 then
        local opts: WeatherSetOptions = { over = seconds }
        return opts
    end
    return nil
end

local function resolve_map_instance(target_map: string | TileAddress): MapInstance?
    if type(target_map) == "string" then
        local extent = sim.map_extent(target_map)
        if extent ~= nil then
            local anchor = sim.map_tile(target_map, 0, 0, extent.lowest)
            if anchor ~= nil then
                return anchor.instance
            end
        end
        local join = sim.join_instance()
        if join ~= nil and join.logical == target_map then
            return join
        end
        return nil
    end
    return target_map.instance
end

local function resolve_live_target(selector: string?): (string | TileAddress)?
    if selector ~= nil then
        return selector
    end
    local join = sim.join_instance()
    if join == nil then
        return nil
    end
    local logical = join.logical
    if logical ~= nil then
        return logical
    end
    return join:tile(0, 0)
end

local function resolve_selector_and_slot(
    target_map: string | TileAddress,
    read_instance: string
): (string?, string)
    if type(target_map) == "string" then
        return target_map, target_map
    end
    local logical = target_map.instance.logical
    if logical ~= nil then
        return logical, logical
    end
    if read_instance ~= "" and sim.map_extent(read_instance) ~= nil then
        return read_instance, read_instance
    end
    local slot_key = if read_instance ~= "" then read_instance else "join"
    return nil, slot_key
end

local function snapshot_sky_light(read: WeatherRead): SkyLightSnapshot
    local light = read.sky_light
    if light ~= nil then
        return {
            color = light.color,
            intensity = light.intensity,
        }
    end
    return {
        color = DEFAULT_CLEAR_SKY_LIGHT.color,
        intensity = DEFAULT_CLEAR_SKY_LIGHT.intensity,
    }
end

local function snapshot_sky_radiation(target_map: string | TileAddress): { [string]: number }
    local baseline: { [string]: number } = {}
    for _, kind in STORM_RADIATION_KINDS do
        baseline[kind] = 0.0
    end
    for _, src in sim.radiation.sources(target_map) do
        if src.origin == "sky" and baseline[src.kind] ~= nil then
            baseline[src.kind] = src.watts
        end
    end
    return baseline
end

local function build_restore_changes(
    cycle: StormCycleRecord
): { [string]: { [string]: number } | SkyLightSnapshot }
    local radiation: { [string]: number } = {}
    for kind, flux in cycle.restore_radiation do
        radiation[kind] = flux
    end
    local sky_light: SkyLightSnapshot = {
        color = cycle.restore_sky_light.color,
        intensity = cycle.restore_sky_light.intensity,
    }
    return {
        radiation = radiation,
        sky_light = sky_light,
    }
end

local function update_status_displays(
    target_map: string | TileAddress,
    line1: string?,
    line2: string?
): ()
    local instance = resolve_map_instance(target_map)
    if instance == nil then
        return
    end
    local cursor: number? = nil
    for _ = 1, MAX_DISPLAY_PAGES do
        local page = sim.query.entities({
            prototype = STATUS_DISPLAY_PROTOTYPE,
            instance = instance,
            after = cursor,
            limit = DISPLAY_PAGE_SIZE,
        })
        for _, display in page.entities do
            if line1 ~= nil then
                sim.field.set({ entity = display, key = DISPLAY_LINE1_FIELD, value = line1 })
            else
                sim.field.clear({ entity = display, key = DISPLAY_LINE1_FIELD })
            end
            if line2 ~= nil then
                sim.field.set({ entity = display, key = DISPLAY_LINE2_FIELD, value = line2 })
            else
                sim.field.clear({ entity = display, key = DISPLAY_LINE2_FIELD })
            end
        end
        local next_cursor = page.next_cursor
        if next_cursor == nil then
            break
        end
        cursor = next_cursor
    end
end

local function arm_phase_timer(slot_key: string, delay_seconds: number): boolean
    local cycle = active_cycles[slot_key]
    if cycle == nil then
        return false
    end
    local total = if delay_seconds < MIN_TIMER_SECONDS then MIN_TIMER_SECONDS else delay_seconds
    local step = total
    for _ = 1, MAX_SEGMENT_HALVINGS do
        local refusal = sim.timer.schedule({
            id = storm.PHASE_TIMER,
            scope = "round",
            delay_seconds = step,
            key = slot_key,
            payload = nil,
        })
        if refusal == nil then
            cycle.remaining_s = total - step
            return true
        end
        if refusal ~= "bad_delay" or step <= 1.0 then
            cycle.remaining_s = 0.0
            return false
        end
        step = math.max(1.0, step // 2)
    end
    cycle.remaining_s = 0.0
    return false
end

local function defer_phase(slot_key: string, delay_s: number, use_clock: boolean?): boolean
    if use_clock then
        local cycle = active_cycles[slot_key]
        if cycle == nil then
            return false
        end
        cycle.due_tick = sim.tick() + math.max(1, sim.ticks(delay_s))
        return true
    end
    return arm_phase_timer(slot_key, delay_s)
end

local function advance_cycle(
    slot_key: string,
    live_target: string | TileAddress,
    start_phase: StormPhase,
    use_clock: boolean?
): StormRefusal?
    local phase: StormPhase? = start_phase
    for _ = 1, MAX_PHASE_STEPS do
        if phase == nil then
            return nil
        end
        local cycle = active_cycles[slot_key]
        if cycle == nil then
            return nil
        end
        cycle.due_tick = nil
        if phase == "warning" then
            sim.message.notify({
                audience = AUDIENCE,
                sender = "Charter Command",
                channel = "Common",
                message = sim.msg("lunatic/tfs:lib.radiation.storm.warning", {}),
            })
            update_status_displays(live_target, DISPLAY_TITLE, DISPLAY_WARNING_LINE2)
            if cycle.warning_s > 0.0 then
                cycle.next_phase = "ramp"
                if defer_phase(slot_key, cycle.warning_s, use_clock) then
                    return nil
                end
            end
            phase = "ramp"
        elseif phase == "ramp" then
            local refusal = sim.weather.set(live_target, storm.STORM_PRESET, over_options(cycle.ramp_s))
            if refusal ~= nil then
                active_cycles[slot_key] = nil
                update_status_displays(live_target, nil, nil)
                return "weather_refused"
            end
            sim.message.notify({
                audience = AUDIENCE,
                sender = "Charter Command",
                channel = "Common",
                message = sim.msg("lunatic/tfs:lib.radiation.storm.onset", {}),
            })
            update_status_displays(live_target, DISPLAY_TITLE, DISPLAY_ACTIVE_LINE2)
            if cycle.ramp_s > 0.0 then
                cycle.next_phase = "peak"
                if defer_phase(slot_key, cycle.ramp_s, use_clock) then
                    return nil
                end
            end
            phase = "peak"
        elseif phase == "peak" then
            if cycle.peak_s > 0.0 then
                cycle.next_phase = "ramp_down"
                if defer_phase(slot_key, cycle.peak_s, use_clock) then
                    return nil
                end
            end
            phase = "ramp_down"
        elseif phase == "ramp_down" then
            local clear_changes = build_restore_changes(cycle)
            sim.weather.set(live_target, clear_changes, over_options(cycle.clear_s))
            if cycle.clear_s > 0.0 then
                cycle.next_phase = "clear"
                if defer_phase(slot_key, cycle.clear_s, use_clock) then
                    return nil
                end
            end
            phase = "clear"
        elseif phase == "clear" then
            local clear_changes = build_restore_changes(cycle)
            active_cycles[slot_key] = nil
            sim.weather.set(live_target, clear_changes, nil)
            sim.message.notify({
                audience = AUDIENCE,
                sender = "Charter Command",
                channel = "Common",
                message = sim.msg("lunatic/tfs:lib.radiation.storm.all_clear", {}),
            })
            update_status_displays(live_target, nil, nil)
            return nil
        end
    end
    return nil
end

local function on_clock_second(_ev: ClockSecondPayload): ()
    if next(active_cycles) == nil then
        return
    end
    local now = sim.tick()
    local due_keys: { string } = {}
    for slot_key, cycle in active_cycles do
        if cycle.due_tick ~= nil and now >= cycle.due_tick then
            due_keys[#due_keys + 1] = slot_key
        end
    end
    if #due_keys == 0 then
        return
    end
    table.sort(due_keys)
    for i = 1, #due_keys do
        local slot_key = due_keys[i]
        local cycle = active_cycles[slot_key]
        if cycle ~= nil then
            local live_target = resolve_live_target(cycle.selector)
            if live_target == nil then
                active_cycles[slot_key] = nil
            else
                advance_cycle(slot_key, live_target, cycle.next_phase, false)
            end
        end
    end
end

local function on_phase_timer(ev: TimerFirePayload): ()
    if ev.timer ~= storm.PHASE_TIMER then
        return
    end
    local slot_key = ev.key
    if slot_key == nil then
        return
    end
    local cycle = active_cycles[slot_key]
    if cycle == nil then
        return
    end
    if cycle.remaining_s > 0.0 then
        local rest = cycle.remaining_s
        cycle.remaining_s = 0.0
        if arm_phase_timer(slot_key, rest) then
            return
        end
    end
    local live_target = resolve_live_target(cycle.selector)
    if live_target == nil then
        active_cycles[slot_key] = nil
        return
    end
    advance_cycle(slot_key, live_target, cycle.next_phase)
end

local function reset_cycles(): ()
    table.clear(active_cycles)
end

local function resolve_staff_target_map(ev: StaffActionPayload): (string | TileAddress)?
    if ev.at ~= nil then
        return ev.at
    end
    local operator = ev.operator
    if operator ~= nil then
        local body = operator.body
        if body ~= nil then
            local site = body.site or body.tile
            if site ~= nil then
                return site
            end
        end
    end
    local join = sim.join_instance()
    if join ~= nil then
        local logical = join.logical
        if logical ~= nil then
            return logical
        end
        return join:tile(0, 0)
    end
    return nil
end

local function handle_storm_cycle_action(ev: StaffActionPayload): StaffResult
    local target_map = resolve_staff_target_map(ev)
    if target_map == nil then
        return { refused = STAFF_NO_MAP }
    end
    local raw_args = ev.args
    local has_args = type(raw_args) == "table"
    local warning_s, ok_warning =
        resolve_duration(if has_args then raw_args.warning_s else nil, storm.DEFAULT_WARNING_SECONDS)
    local ramp_s, ok_ramp =
        resolve_duration(if has_args then raw_args.ramp_s else nil, storm.DEFAULT_RAMP_SECONDS)
    local peak_s, ok_peak =
        resolve_duration(if has_args then raw_args.peak_s else nil, storm.DEFAULT_PEAK_SECONDS)
    local clear_s, ok_clear =
        resolve_duration(if has_args then raw_args.clear_s else nil, storm.DEFAULT_CLEAR_SECONDS)
    if not (ok_warning and ok_ramp and ok_peak and ok_clear) then
        return { refused = STAFF_BAD_TIMING }
    end
    local refusal = storm.start(target_map, {
        warning_s = warning_s,
        ramp_s = ramp_s,
        peak_s = peak_s,
        clear_s = clear_s,
    }, true)
    if refusal == "no_map" then
        return { refused = STAFF_NO_MAP }
    end
    if refusal == "invalid_timing" then
        return { refused = STAFF_BAD_TIMING }
    end
    if refusal == "weather_refused" then
        return { refused = STAFF_WEATHER_REFUSED }
    end
    return true
end

-- Start a full warning -> ramp -> peak -> ramp_down -> clear radiation storm
-- cycle on `target_map`. Returns nil when started or a refusal word.
function storm.start(
    target_map: string | TileAddress,
    opts: StormOptions?,
    defer_via_clock: boolean?
): StormRefusal?
    local warning_s, ok_warning =
        resolve_duration(if opts ~= nil then opts.warning_s else nil, storm.DEFAULT_WARNING_SECONDS)
    local ramp_s, ok_ramp =
        resolve_duration(if opts ~= nil then opts.ramp_s else nil, storm.DEFAULT_RAMP_SECONDS)
    local peak_s, ok_peak =
        resolve_duration(if opts ~= nil then opts.peak_s else nil, storm.DEFAULT_PEAK_SECONDS)
    local clear_s, ok_clear =
        resolve_duration(if opts ~= nil then opts.clear_s else nil, storm.DEFAULT_CLEAR_SECONDS)
    if not (ok_warning and ok_ramp and ok_peak and ok_clear) then
        return "invalid_timing"
    end
    if warning_s == nil or ramp_s == nil or peak_s == nil or clear_s == nil then
        return "invalid_timing"
    end

    local read = sim.weather.read(target_map)
    if read == nil then
        return "no_map"
    end
    local selector, slot_key = resolve_selector_and_slot(target_map, read.instance)
    local prior = active_cycles[slot_key]
    local restore_sky_light = if prior ~= nil then prior.restore_sky_light else snapshot_sky_light(read)
    local restore_radiation =
        if prior ~= nil then prior.restore_radiation else snapshot_sky_radiation(target_map)
    if prior ~= nil and not defer_via_clock then
        sim.timer.cancel({ scope = "round", id = storm.PHASE_TIMER, key = slot_key })
    end

    active_cycles[slot_key] = {
        selector = selector,
        next_phase = "warning",
        remaining_s = 0.0,
        due_tick = nil,
        warning_s = warning_s,
        ramp_s = ramp_s,
        peak_s = peak_s,
        clear_s = clear_s,
        restore_sky_light = restore_sky_light,
        restore_radiation = restore_radiation,
    }
    return advance_cycle(slot_key, target_map, "warning", defer_via_clock)
end

-- Cancel any active storm cycle on `target_map`, restoring baseline sky
-- radiation and sky light and blanking public status displays.
function storm.cancel(target_map: string | TileAddress): boolean
    local read = sim.weather.read(target_map)
    if read == nil then
        return false
    end
    local _, slot_key = resolve_selector_and_slot(target_map, read.instance)
    local cycle = active_cycles[slot_key]
    if cycle == nil then
        return false
    end
    active_cycles[slot_key] = nil
    sim.timer.cancel({ scope = "round", id = storm.PHASE_TIMER, key = slot_key })
    sim.weather.set(target_map, build_restore_changes(cycle), nil)
    update_status_displays(target_map, nil, nil)
    return true
end

-- Register radiation storm messages, round phase timer, lifecycle resets, and
-- the `lunatic/tfs:radiation_storm_cycle` staff action.
function storm.register(): ()
    if registered then
        return
    end
    registered = true

    sim.define("message", MSG_WARNING, { placeholders = {} })
    sim.define("message", MSG_ONSET, { placeholders = {} })
    sim.define("message", MSG_ALL_CLEAR, { placeholders = {} })

    local phase_timer = sim.define("timer", storm.PHASE_TIMER, {
        scope = "round",
        keyed = true,
    })
    phase_timer:handle("timer.fire", { kind = "react" }, on_phase_timer)
    sim.handle("clock.second", { kind = "react" }, on_clock_second)

    sim.handle("round.bootstrap", { kind = "react" }, reset_cycles)
    sim.handle("round.end", { kind = "react" }, reset_cycles)

    local action = sim.define("staff_action", storm.STAFF_ACTION_ID, {
        requires = "tfs_staff.weather",
        label_key = "lunatic/tfs:staff.radiation_storm_cycle",
        description_key = "lunatic/tfs:staff.radiation_storm_cycle_help",
        group = "weather",
        confirm = false,
        target = "none",
        args = {
            warning_s = { type = "number", optional = true },
            ramp_s = { type = "number", optional = true },
            peak_s = { type = "number", optional = true },
            clear_s = { type = "number", optional = true },
        },
    })
    action:handle("staff.action", { kind = "replace" }, handle_storm_cycle_action)
end

return storm
