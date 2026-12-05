-- WHEN A SHIFT ENDS, in one place.
--
-- The engine knows no round length. On `round.start`, the active mode
-- schedules round-scoped long timers for its warning marks and its closing
-- deadline, and replaces the world only after content has said
-- `sim.round.finish`. The hour is this pack's opinion, and it is the same
-- opinion under every mode, so it lives here rather than once per
-- `gamemodes/` file.
--
-- A mode declares the numbers in `rules.shift` and binds `shift.on_start` and
-- `shift.on_end` to `round.start` and `round.end`; `content/main.luau`
-- declares the round-scoped timers and binds `shift.on_timer_fire` to
-- `timer.fire`. Everything else -- what counts as a legal declaration, when
-- each warning goes out, and which sentence it is -- is below.
--
-- NOTHING HERE MAY RAISE. A handler that throws is disabled for the
-- rest of the shift, so one runtime error before the last second would
-- be a round that never ends. The arithmetic is over numbers `validate`
-- already accepted, and no call below reads round-scoped vars -- which stop
-- being legal the moment `round.end` returns.

export type Rules = {
    shift_minutes: number,
    grace_seconds: number,
    warnings: { number },
    announcer: string,
    channel: string,
}

local shift = {}

-- Everyone still watching the station, ghosts included
-- (content/audiences.luau).
local AUDIENCE = "lunatic/tfs:round"

local WARNING = "lunatic/tfs:shift_warning"
local FINAL_MINUTE = "lunatic/tfs:shift_final_minute"
local OVER = "lunatic/tfs:shift_over"

local WARNING_TIMER = "lunatic/tfs:shift_warning_timer"
local END_TIMER = "lunatic/tfs:shift_end"

shift.WARNING_TIMER = WARNING_TIMER
shift.END_TIMER = END_TIMER

local MINUTE = 60
local MAX_MINUTES = 1440
-- The engine's own ceiling on a round-end grace, refused here rather
-- than clamped there: a mode that asked for more would be shortened
-- without being told (`crates/lunatic-script-host/src/effect/request_payloads.rs`,
-- `MAX_ROUND_END_GRACE_SECS`).
local MAX_GRACE = 120

-- Pure mode rules of the active round, set on `round.start` and cleared on
-- `round.end`. Holds no round handles or mutable world state.
local active_rules: Rules? = nil

-- Seconds each armed shift timer still has to wait after its current segment,
-- by `slot`: an operator's timer ceiling (`--script-limits`) can be shorter
-- than the shift, so a long wait is armed as a chain of accepted segments.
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
    if not whole(rules.shift_minutes, 1, MAX_MINUTES) then
        fail(mode, "shift_minutes must be a whole number of minutes from 1 to " .. MAX_MINUTES)
    end
    if not whole(rules.grace_seconds, 0, MAX_GRACE) then
        fail(mode, "grace_seconds must be a whole number of seconds from 0 to " .. MAX_GRACE)
    end
    if type(rules.warnings) ~= "table" then
        fail(mode, "warnings must be a list of seconds-remaining marks")
    end
    -- `on_start` walks the marks with `ipairs`, which stops at the
    -- first hole and never sees a named key. Counting `pairs` against
    -- the length is what makes a mark that would silently never fire a
    -- load failure instead.
    local entries = 0
    for _ in pairs(rules.warnings) do
        entries += 1
    end
    if entries ~= #rules.warnings then
        fail(mode, "warnings must be a dense list, with no gaps and no named keys")
    end
    local total = rules.shift_minutes * MINUTE
    local seen: { [number]: boolean } = {}
    for _, mark in ipairs(rules.warnings) do
        -- A mark is a whole minute of REMAINING time, so the crew hears
        -- a round number and the sentence needs no fractions.
        if not whole(mark, MINUTE, total - MINUTE) or mark % MINUTE ~= 0 then
            fail(mode, "each warning must be a whole minute of remaining time inside the shift")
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

-- Arms one shift timer for `seconds`; a refusal is a ledger row, never a raise.
local function arm_timer(timer: string, key: string?, payload: { minutes: number }?, seconds: number): boolean
    local rest, refusal = shift.arm(function(step: number): string?
        return sim.timer.schedule({
            id = timer,
            scope = "round",
            delay_seconds = step,
            key = key,
            payload = payload,
        })
    end, seconds)
    if rest == nil then
        left_after[slot(timer, key)] = nil
        sim.ledger.record({
            kind = "lunatic/tfs:shift_timer_refused",
            fields = { timer = timer, key = key, reason = refusal or "unknown" },
        })
        return false
    end
    left_after[slot(timer, key)] = rest
    return true
end

-- Schedules the shift's warning marks and closing deadline on `round.start`.
function shift.on_start(rules: Rules): ()
    active_rules = rules
    left_after = {}
    local total = rules.shift_minutes * MINUTE
    arm_timer(END_TIMER, nil, nil, total)
    for _, mark in ipairs(rules.warnings) do
        arm_timer(WARNING_TIMER, tostring(mark), { minutes = mark // MINUTE }, total - mark)
    end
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
    sim.timer.cancel({ scope = "round", id = END_TIMER })
    for _, mark in ipairs(rules.warnings) do
        sim.timer.cancel({ scope = "round", id = WARNING_TIMER, key = tostring(mark) })
    end
end

-- Fires each warning mark once and asks the engine to finish the round once
-- at the shift's end.
function shift.on_timer_fire(ev: TimerFirePayload): ()
    local rules = active_rules
    if rules == nil then
        return
    end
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
    -- "in one minute" is its own sentence, not a plural with a
    -- one in it (docs/LOCALIZATION.md §5).
    if minutes == 1 then
        shift.announce(rules, sim.msg(FINAL_MINUTE, {}))
    else
        shift.announce(rules, sim.msg(WARNING, { minutes = minutes }))
    end
end

-- The round entered finalization. Cancel any unspent shift timers so an early
-- end announces no warning during grace, then deliver the closing line.
function shift.on_end(rules: Rules): ()
    shift.cancel(rules)
    active_rules = nil
    shift.announce(rules, sim.msg(OVER, {}))
end

return shift
