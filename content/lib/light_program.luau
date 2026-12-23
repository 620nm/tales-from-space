-- What a ceiling light's program is asked, and what the light makes of its
-- answer. Nothing here writes the world.
--
-- The program (reference/scripts/light.luau) picks a color and a brightness.
-- The light alone says what that costs, how far it reaches and how much of it
-- its own cell can drive.
--
-- The stock look is the stock program's answer and is written nowhere else. A
-- light whose own program gives none is lit by running the original, compiled
-- once from the file every light is made with, before anybody can edit one.
local guest_plan = require("@lib/guest_plan")
local netmsg = require("@lib/netmsg")
local program_slot = require("@lib/program_slot")

local light_program = {}

export type Warning = { level: netmsg.AirLevel, cause: netmsg.AirCause }
export type WarningRow = {
    from: string, -- the alarm's address
    cause: netmsg.AirCause,
    level: netmsg.AirLevel,
    heard: number, -- the tick it was last said
}
-- What the program is asked; the guest reads each field as a global.
export type LightInputs = {
    feed: { source: "grid" | "store", level: number, low: boolean },
    warnings: { Warning },
    settings: { color: string, brightness: number },
    beat: number?,
}
export type LightLook = {
    color: string,
    power: number,
    range: number,
    watts: number, -- off the grid
    pulse_s: number, -- 0 burns steadily
    pulse_min: number?,
    again: number?, -- half seconds between beats, when it asked for them
}
-- `look` is nil when there is none to give: the light keeps what it burns.
export type LightVerdict = {
    read look: LightLook?,
    read faulted: boolean?, -- nil when the program was not run
    read later: boolean, -- the tick's runs were spent: ask again
}

light_program.SLOT = "look"
local STOCK_NAME = "light"
local STOCK_EXT = "disl"
light_program.STOCK_FILE = STOCK_NAME .. "." .. STOCK_EXT

-- A fitting at full brightness: tg's `bulb_power` (light.dm:26), the reach
-- every room here was tuned against, and a 4 ft T12 tube's 40 W.
light_program.FITTING = table.freeze({ range = 6, power = 1.0, watts = 40 })
-- tg's LIGHT_EMERGENCY_POWER_USE (lights.dm:2): what its own cell gives it.
light_program.CELL_WATTS = 2

-- On its own cell: a quarter of the reach, and three quarters of the cell's
-- level but never under half (tg light.dm:67-73, :536-538). The cell's draw is
-- fixed, so no program gets more out of it.
local CELL_RANGE = light_program.FITTING.range * 0.25
local CELL_SHARE = 0.75
local CELL_LEAST = 0.5

-- Three flashes a second at most.
local SHORTEST_PULSE_SECONDS = 1 / 3
local LONGEST_PULSE_SECONDS = 60
local DEFAULT_PULSE_MIN = 0.25
-- The grain beats are counted in, the shortest one, and the longest.
light_program.BEAT_SECONDS = 0.5
local LONGEST_BEAT_SECONDS = 60
local MOST_JUDGED = 32

local ANSWER_FIELDS: { [string]: boolean } =
    { color = true, brightness = true, pulse_s = true, pulse_min = true, again_s = true }
table.freeze(ANSWER_FIELDS)

-- The causes a warning may name, most important first, and how bad it may be.
local CAUSES: { netmsg.AirCause } = {}
for cause in netmsg.importance do
    CAUSES[#CAUSES + 1] = cause :: netmsg.AirCause -- `importance` is keyed by them
end
table.sort(CAUSES, function(a, b)
    return netmsg.importance[a] > netmsg.importance[b]
end)
table.freeze(CAUSES)
local LEVELS: { netmsg.AirLevel } = { "hazard", "warning" }
table.freeze(LEVELS)
light_program.CAUSES = CAUSES
light_program.LEVELS = LEVELS

local LATER: LightVerdict = { later = true }
table.freeze(LATER)

-- The original program, set by the first light made and never replaced.
local stock: DislProgram? = nil
-- What the original answered this tick, by the inputs it reads.
local stock_answers: { [string]: LightVerdict } = {}
local stock_tick = -1
-- The questions judged this tick, a run or two each.
local judged = 0
local judged_tick = -1
-- The last outcome judged: lights that share a run come one after another.
local judged_outcome: program_slot.RunOutcome? = nil
local judged_verdict: LightVerdict = LATER

function light_program.is_color(value: unknown): boolean
    return type(value) == "string" and value:find("^#%x%x%x%x%x%x$") ~= nil
end

-- A cell's level, 0 to 1, as the whole tenths a program is told.
function light_program.tenths(level: number): number
    return (level * 10 + 0.5) // 1
end

-- The most a light burns on its own cell, `tenths` full.
function light_program.cell_brightness(tenths: number): number
    local share = CELL_SHARE * tenths / 10
    return if share > CELL_LEAST then share else CELL_LEAST
end

-- What a program is told of the warnings standing: each cause once, at its
-- worst, hazards before warnings and the more important cause first.
function light_program.standing(rows: { WarningRow }?): { Warning }
    local warnings: { Warning } = {}
    if rows == nil then
        return warnings
    end
    local worst: { [string]: netmsg.AirLevel } = {}
    for _, row in rows do
        if worst[row.cause] ~= "hazard" then
            worst[row.cause] = row.level
        end
    end
    for _, level in LEVELS do
        for _, cause in CAUSES do
            if worst[cause] == level then
                warnings[#warnings + 1] = { level = level, cause = cause }
            end
        end
    end
    return warnings
end

-- A program's whole answer as a look, or nil when any of it is wrong.
local function read_look(value: unknown, inputs: LightInputs): LightLook?
    if not guest_plan.fields(value, ANSWER_FIELDS) then
        return nil
    end
    local answer = value :: { [string]: unknown }
    local color, brightness = answer.color, answer.brightness
    local pulse_s = if answer.pulse_s == nil then 0 else answer.pulse_s
    local pulse_min = if answer.pulse_min == nil then DEFAULT_PULSE_MIN else answer.pulse_min
    local again_s = answer.again_s
    if
        type(color) ~= "string"
        or not light_program.is_color(color)
        or type(brightness) ~= "number"
        or not guest_plan.finite(brightness, 0, 1)
        or type(pulse_s) ~= "number"
        or not (
            pulse_s == 0
            or guest_plan.finite(pulse_s, SHORTEST_PULSE_SECONDS, LONGEST_PULSE_SECONDS)
        )
        or type(pulse_min) ~= "number"
        or not guest_plan.finite(pulse_min, 0, 1)
    then
        return nil
    end
    local again: number? = nil
    if again_s ~= nil then
        if
            type(again_s) ~= "number"
            or pulse_s ~= 0 -- a pulse restarted on a beat could outrun the cap
            or not guest_plan.finite(again_s, light_program.BEAT_SECONDS, LONGEST_BEAT_SECONDS)
        then
            return nil
        end
        again = math.ceil(again_s / light_program.BEAT_SECONDS)
    end
    local fitting = light_program.FITTING
    local range, watts = fitting.range, fitting.watts * brightness
    if inputs.feed.source == "store" then
        local most = light_program.cell_brightness(inputs.feed.level)
        brightness = if brightness > most then most else brightness
        range, watts = CELL_RANGE, 0
    end
    return {
        color = color:upper(),
        power = fitting.power * brightness,
        range = range,
        watts = watts,
        pulse_s = pulse_s,
        pulse_min = if pulse_s > 0 then pulse_min else nil,
        again = again,
    }
end

-- Whether this tick's lights have asked enough: a tick holds 192 runs, and the
-- alarms and the power boxes need theirs.
function light_program.busy(): boolean
    return judged >= MOST_JUDGED and judged_tick == sim.tick()
end

-- One spelling of what the stock program reads.
local function stock_key(inputs: LightInputs): string
    local feed, settings = inputs.feed, inputs.settings
    local key = feed.source
        .. feed.level
        .. (if feed.low then "low" else "")
        .. settings.color
        .. settings.brightness
    for _, warning in inputs.warnings do
        key ..= warning.level .. warning.cause
    end
    return key
end

local function run_stock(inputs: LightInputs): LightVerdict
    if stock == nil then
        return { later = false }
    end
    local result = sim.disl.run(stock, {
        feed = inputs.feed,
        warnings = inputs.warnings,
        settings = inputs.settings,
    })
    if result.ok then
        return { look = read_look(result.value, inputs), later = false }
    end
    return { later = result.fault == "throttled" }
end

-- The stock look for `inputs`; one run a tick for lights that ask the same.
local function stock_verdict(inputs: LightInputs): LightVerdict
    local now = sim.tick()
    if now ~= stock_tick then
        stock_tick = now
        stock_answers = {}
    end
    local key = stock_key(inputs)
    local known = stock_answers[key]
    if known then
        return known
    end
    local asked = run_stock(inputs)
    stock_answers[key] = asked
    return asked
end

local function judge(outcome: program_slot.RunOutcome, inputs: LightInputs): LightVerdict
    if outcome.outcome == "throttled" then
        return LATER
    end
    if outcome.outcome == "ran" then
        local look = read_look(outcome.value, inputs)
        if look ~= nil then
            return { look = look, faulted = false, later = false }
        end
    end
    local fallback = stock_verdict(inputs)
    return {
        look = fallback.look,
        faulted = outcome.outcome ~= "empty",
        later = fallback.later,
    }
end

-- What `light` should burn for `inputs`. A light with no program, or one whose
-- program faults or answers wrongly, gets the stock look.
function light_program.ask(light: Handle, inputs: LightInputs): LightVerdict
    local outcome = program_slot.run_shared(light, light_program.SLOT, {
        feed = inputs.feed,
        warnings = inputs.warnings,
        settings = inputs.settings,
        beat = inputs.beat,
    })
    if outcome ~= judged_outcome then
        local now = sim.tick()
        judged = if now == judged_tick then judged + 1 else 1
        judged_tick = now
        judged_outcome = outcome
        judged_verdict = judge(outcome, inputs)
    end
    return judged_verdict
end

-- Keeps the original program from a light just made. A map may run another in
-- its slot; the file it was made with is there either way.
function light_program.remember_stock(light: Handle): ()
    if stock ~= nil then
        return
    end
    for _, file in sim.documents.list(light) or {} do
        if file.name == STOCK_NAME and file.ext == STOCK_EXT then
            local page = sim.documents.read(light, file.uid)
            if page == nil then
                return
            end
            local compiled = sim.disl.compile(page.body)
            if type(compiled) == "table" then
                return -- a rejection; the engine refused the seed aloud
            end
            stock = compiled
            return
        end
    end
end

return light_program
