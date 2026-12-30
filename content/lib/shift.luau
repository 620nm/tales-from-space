-- Shift deadlines use simulation time from the first crew spawn in Space
-- Station and from round start in Free Build. The same round timers carry
-- both the closing deadline and the warnings across short operator limits.
local timings = require("@lib/shuttles/timings")

local shift = {}

export type Rules = {
    grace_seconds: number,
    warnings: { number },
    announcer: string,
    channel: string,
}

export type Schedule = {
    total_seconds: number,
    warnings: { number },
    departures: timings.DepartureTimes,
}

-- A wake starts untried (nil). False keeps its deadline on the second clock.
export type FlightWake = { due_tick: number, armed: boolean? }

-- Nil retries the wake. Only a confirmed departure merits an announcement.
type FlightHandler = (string, timings.DepartureTimes) -> boolean?
type FlightWakes = { [string]: FlightWake }
type ReserveFlight = (key: string, delay_ticks: number, retry: boolean) -> boolean
type FlightClock = {
    handler: FlightHandler,
    wakes: FlightWakes,
    retry: boolean,
}
type ShiftClock = {
    rules: Rules,
    schedule: Schedule,
    flights: FlightClock?,
    announced: boolean,
}
type ShiftPayload = { minutes: number } | { first_tick: number }

-- Everyone still watching the station, ghosts included
-- (content/audiences.luau).
local AUDIENCE = "lunatic/tfs:round"

local WARNING = "lunatic/tfs:shift_warning"
local FINAL_MINUTE = "lunatic/tfs:shift_final_minute"
local OVER = "lunatic/tfs:shift_over"

local WARNING_TIMER = "lunatic/tfs:shift_warning_timer"
local FLIGHT_TIMER = "lunatic/tfs:shift_flight"
local END_TIMER = "lunatic/tfs:shift_end"
local SERVICE_TIMER = "lunatic/tfs:passenger_service"

shift.WARNING_TIMER = WARNING_TIMER
shift.END_TIMER = END_TIMER
shift.FLIGHT_TIMER = FLIGHT_TIMER
shift.SERVICE_TIMER = SERVICE_TIMER

-- The berth owns the precise move deadlines, including each flight's last tick.
local INBOUND = "departures_inbound"
local OUTBOUND = "departures_outbound"
local FLIGHT_KEYS = table.freeze({ INBOUND, OUTBOUND })
local DEPARTURE_NOTICE = "lunatic/tfs:departure_notice"
local DEPARTURE_APPROACH = "lunatic/tfs:departure_approach"

local MINUTE = 60
-- The engine's own ceiling on a round-end grace, refused here rather
-- than clamped there: a mode that asked for more would be shortened
-- without being told (`crates/lunatic-script-host/src/effect/request_payloads.rs`,
-- `MAX_ROUND_END_GRACE_SECS`).
local MAX_GRACE = 120

-- Both services and all timer segments use the same next-round setting.
local active_clock: ShiftClock? = nil
-- Only a rejected timer needs the mode's one-second clock as a backstop.
local unarmed_services: { [string]: number } = {}

-- Seconds left after the current segment of a warning or closing timer.
-- An operator's timer ceiling (`--script-limits`) can be shorter than the shift.
local left_after: { [string]: number } = {}

local function slot(timer: string, key: string?): string
    return timer .. "/" .. (key or "")
end

local function fail(mode: string, detail: string): never
    error("gamemodes/" .. mode .. " rules.shift: " .. detail)
end

local function whole(value: unknown, low: number, high: number): boolean
    return type(value) == "number" and value % 1 == 0 and value >= low and value <= high
end

local function nonempty(value: unknown): boolean
    return type(value) == "string" and #value > 0
end

-- Checked where the mode file declares it, so a typo is a `--load-only`
-- failure rather than a shift that quietly never ends.
function shift.validate(mode: string, rules: Rules): ()
    if type(rules) ~= "table" then
        fail(mode, "must be a table")
    end
    if not whole(rules.grace_seconds, 0, MAX_GRACE) then
        fail(mode, "grace_seconds must be a whole number of seconds from 0 to " .. MAX_GRACE)
    end
    if type(rules.warnings) ~= "table" then
        fail(mode, "warnings must be a list of seconds-remaining marks")
    end
    -- Counting generalized iteration entries against `#` makes a warning
    -- mark past a hole or on a named key a load failure instead of silent drift.
    local entries = 0
    for _ in rules.warnings do
        entries += 1
    end
    if entries ~= #rules.warnings then
        fail(mode, "warnings must be a dense list, with no gaps and no named keys")
    end
    local seen: { [number]: boolean } = {}
    for _, mark in rules.warnings do
        -- A mark is a whole minute of REMAINING time, so the crew hears
        -- a round number and the sentence needs no fractions.
        if type(mark) ~= "number" or mark < MINUTE or mark % MINUTE ~= 0 then
            fail(mode, "each warning must be a positive whole minute of remaining time")
        end
        if seen[mark] then
            fail(mode, "warnings must not repeat a mark")
        end
        seen[mark] = true
    end
    if not nonempty(rules.announcer) then
        fail(mode, "announcer must be a non-empty name")
    end
    if not nonempty(rules.channel) then
        fail(mode, "channel must be a non-empty name")
    end
end

function shift.announce(rules: Rules, message: Message | string): ()
    sim.message.notify({
        audience = AUDIENCE,
        sender = rules.announcer,
        channel = rules.channel,
        message = message,
    })
end

-- Arms a wait of `seconds` through `schedule`, halving a delay refused as
-- `bad_delay` until one is accepted. Answers the seconds still to wait once
-- the armed segment fires, or nil and the refusal word.
function shift.arm(schedule: (number) -> string?, seconds: number): (number?, string?)
    local step = seconds
    while true do
        local refusal = schedule(step)
        if refusal == nil then
            return seconds - step, nil
        end
        if refusal ~= "bad_delay" or step <= 1 then
            return nil, refusal
        end
        step = math.max(1, step // 2)
    end
end

-- Record the first refusal once even if the second clock retries for a while.
local function arm_timer(
    timer: string,
    key: string?,
    payload: ShiftPayload?,
    seconds: number,
    retry: boolean?
): boolean
    local rest, refusal = shift.arm(function(step: number): string?
        return sim.timer.schedule({
            id = timer,
            scope = "round",
            delay_seconds = step,
            key = key,
            payload = payload,
        })
    end, seconds)
    -- Flights retain their absolute deadlines even if a segment fires late.
    if timer ~= FLIGHT_TIMER then
        left_after[slot(timer, key)] = if rest and rest > 0 then rest else nil
    end
    if rest == nil and not retry then
        sim.ledger.record({
            kind = "lunatic/tfs:shift_timer_refused",
            fields = { timer = timer, key = key, reason = refusal or "unknown" },
        })
    end
    return rest ~= nil
end

local function arm_flight(key: string, ticks: number, retry: boolean): boolean
    return arm_timer(FLIGHT_TIMER, key, nil, sim.seconds(ticks), retry)
end

-- Offer unarmed wakes in flight order as (key, delay in ticks, retry).
-- Return true while any still need a poll. A late flight wakes next tick.
function shift.arm_flights(wakes: FlightWakes, now: number, arm: ReserveFlight): boolean
    local pending = false
    for _, key in FLIGHT_KEYS do
        local wake = wakes[key]
        if wake and not wake.armed then
            local delay = if wake.due_tick > now then wake.due_tick - now else 1
            wake.armed = arm(key, delay, wake.armed == false)
            if not wake.armed then
                pending = true
            end
        end
    end
    return pending
end

-- Keep the original spawn tick through either wake. A refused timer stays
-- on the clock until resolved, without reissuing a refused order every second.
function shift.defer_service(placement: string, first_tick: number): ()
    if not unarmed_services[placement]
        and not arm_timer(SERVICE_TIMER, placement, { first_tick = first_tick }, timings.EXPECT_SECONDS)
    then
        unarmed_services[placement] = first_tick
    end
end

function shift.service_pending(placement: string): boolean
    return unarmed_services[placement] ~= nil
        or sim.timer.remaining({ scope = "round", id = SERVICE_TIMER, key = placement }) ~= nil
end

function shift.poll_service(placement: string, start: (string, number) -> boolean): ()
    local first_tick = unarmed_services[placement]
    if first_tick then
        if start(placement, first_tick) then
            unarmed_services[placement] = nil
        end
    elseif placement == "departures" then
        local flights = if active_clock then active_clock.flights else nil
        if flights and flights.retry then
            flights.retry = shift.arm_flights(flights.wakes, sim.tick(), arm_flight)
        end
    end
end

-- A countdown mark must be strictly inside this shift. A shorter round
-- keeps the same mode tuning without arming a zero or negative delay.
function shift.schedule(minutes: number, warnings: { number }): Schedule
    local total = minutes * MINUTE
    local marks: { number } = {}
    for _, mark in warnings do
        if mark < total then
            marks[#marks + 1] = mark
        end
    end
    return { total_seconds = total, warnings = marks, departures = timings.departures(total) }
end

-- The shift clock starts even if a shuttle survey needs another tick.
function shift.on_start(rules: Rules): ()
    local minutes = sim.setting.get("lunatic/tfs:shift_minutes")
    if type(minutes) ~= "number" then
        error("shift_minutes must be an integer")
    end
    local schedule = shift.schedule(minutes, rules.warnings)
    active_clock = { rules = rules, schedule = schedule, flights = nil, announced = false }
    left_after = {}
    arm_timer(END_TIMER, nil, nil, schedule.total_seconds)
    for _, mark in schedule.warnings do
        local delay = schedule.total_seconds - mark
        arm_timer(WARNING_TIMER, tostring(mark), { minutes = mark // MINUTE }, delay)
    end
end

-- A delayed survey spends part of the lead time before the launch.
function shift.start_flights(first_spawn_tick: number, flights: FlightHandler): ()
    local clock = active_clock
    if not clock or clock.flights then
        return
    end
    local times = clock.schedule.departures
    local wakes: FlightWakes = {
        [INBOUND] = { due_tick = first_spawn_tick + sim.ticks(times.inbound_seconds) },
        [OUTBOUND] = { due_tick = first_spawn_tick + sim.ticks(times.outbound_seconds) },
    }
    clock.flights = {
        handler = flights,
        wakes = wakes,
        retry = shift.arm_flights(wakes, sim.tick(), arm_flight),
    }
end

-- Seconds remaining until the shift's closing timer fires, or nil once over.
function shift.remaining_seconds(): number?
    local segment = sim.timer.remaining({ scope = "round", id = END_TIMER })
    if segment == nil then
        return nil
    end
    return segment + (left_after[slot(END_TIMER, nil)] or 0)
end

-- Cancels every pending shift timer for `rules`.
function shift.cancel(rules: Rules): ()
    left_after = {}
    table.clear(unarmed_services)
    sim.timer.cancel({ scope = "round", id = SERVICE_TIMER, key = "arrivals" })
    sim.timer.cancel({ scope = "round", id = SERVICE_TIMER, key = "departures" })
    sim.timer.cancel({ scope = "round", id = END_TIMER })
    local clock = active_clock
    if clock and clock.flights then
        sim.timer.cancel({ scope = "round", id = FLIGHT_TIMER, key = INBOUND })
        sim.timer.cancel({ scope = "round", id = FLIGHT_TIMER, key = OUTBOUND })
        clock.flights = nil
    end
    for _, mark in rules.warnings do
        sim.timer.cancel({ scope = "round", id = WARNING_TIMER, key = tostring(mark) })
    end
end

-- A short timer segment may end before the wake is due. Only dispatch
-- can request a new deadline, while it waits for the berth to be ready.
local function fire_flight(clock: ShiftClock, key: string): ()
    local flights = clock.flights
    if not flights then
        return
    end
    local wake = flights.wakes[key]
    if not wake or not wake.armed then
        return
    end
    local now = sim.tick()
    if now >= wake.due_tick then
        local started = flights.handler(key, clock.schedule.departures)
        if started ~= nil then
            flights.wakes[key] = nil
            if started and key == INBOUND and not clock.announced then
                shift.announce(clock.rules, sim.msg(DEPARTURE_APPROACH, {}))
                clock.announced = true
            end
            return
        end
        wake.due_tick = now + sim.ticks(timings.EXPECT_SECONDS)
    end
    wake.armed = nil
    flights.retry = shift.arm_flights(flights.wakes, now, arm_flight)
end

-- Fires each warning mark once and asks the engine to finish the round once
-- at the shift's end.
function shift.on_timer_fire(ev: TimerFirePayload): ()
    local clock = active_clock
    if clock == nil then
        return
    end
    if ev.timer == FLIGHT_TIMER then
        if ev.key then
            fire_flight(clock, ev.key)
        end
        return
    end
    local rules = clock.rules
    -- A segment of a longer wait re-arms the rest; if that is refused the
    -- mark fires now rather than never.
    local rest = left_after[slot(ev.timer, ev.key)]
    if rest ~= nil and rest > 0 then
        local payload = if ev.timer == WARNING_TIMER then ev.payload else nil
        if arm_timer(ev.timer, ev.key, payload, rest) then
            return
        end
    end
    left_after[slot(ev.timer, ev.key)] = nil
    if ev.timer == END_TIMER then
        sim.round.finish({ grace_seconds = rules.grace_seconds })
        return
    end
    if ev.timer ~= WARNING_TIMER then
        return
    end
    local payload = ev.payload
    local minutes = if type(payload) == "table" then (payload :: { minutes: unknown }).minutes else nil
    if type(minutes) ~= "number" then
        return
    end
    -- Only an armed arrival replaces the normal countdown. Otherwise a
    -- successful inbound dispatch announces the approach when it starts.
    local inbound = if clock.flights then clock.flights.wakes[INBOUND] else nil
    if inbound and inbound.armed and minutes * MINUTE == timings.NOTICE_BEFORE_END_SECONDS then
        shift.announce(rules, sim.msg(DEPARTURE_NOTICE, {}))
        clock.announced = true
    elseif minutes == 1 then
        -- The final minute has its own sentence (docs/LOCALIZATION.md §5).
        shift.announce(rules, sim.msg(FINAL_MINUTE, {}))
    else
        shift.announce(rules, sim.msg(WARNING, { minutes = minutes }))
    end
end

-- The round entered finalization. Cancel any unspent shift timers so an early
-- end announces no warning during grace, then deliver the closing line.
function shift.on_end(rules: Rules): ()
    shift.cancel(rules)
    active_clock = nil
    shift.announce(rules, sim.msg(OVER, {}))
end

return shift
