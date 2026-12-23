-- What the program in an area power box's `power` slot is asked, what it may
-- answer, and the ladder that stands in when it answers nothing
-- (docs/power/area-boxes.md, "The panel ladder").
--
-- The program says which load classes the room gets, whether the power alarm is
-- up and whether the box speaks. It throws nothing: every word here goes back to
-- lib/power/area_power_panel.luau, which holds a tripped breaker and an empty
-- cell above it.
local guest_plan = require("@lib/guest_plan")
local load_classes = require("@lib/load_classes")
local netmsg = require("@lib/netmsg")
local program_advice = require("@lib/program_advice")

local area_power_program = {}

export type PowerFacts = {
    percent: number, -- of the cell, whole, rounded down
    charging: boolean,
    tripped: boolean,
    low: boolean, -- the circuit runs on stored power
    alarm: boolean, -- as it stands now
    gates: { [string]: boolean }, -- by load class, as they stand now
}
export type PowerAnswer = { gates: { [string]: boolean }, alarm: boolean, say: boolean }
export type PowerAdvice = program_advice.Advice<PowerAnswer>
-- What a networked box would report now, and what its network last heard of it.
export type PowerVoice = {
    -- The latest report alone, which is also the box's last message; nil until
    -- the box was first settled.
    report: netmsg.PowerReport?,
    -- Whether the program lets the box say it.
    say: boolean,
    said: netmsg.PowerReport?,
}

area_power_program.SLOT = "power"
area_power_program.FAULT = "lunatic/tfs:power_program_faulted"

-- tg's autoset, one rung per load class in percent of the cell: a class keeps
-- delivering while the cell is at or over its rung -- equipment to 30, lighting
-- to 15, the room's air until it is empty (apc_main.dm:11, :13, :637-664).
-- reference/scripts/area_power.luau says the same numbers to a player;
-- tests/power/area_power_program_test.luau holds the two together.
local RUNGS: { [string]: number } = { equipment = 30, lighting = 15, environment = 0 }
-- The power alarm goes up with the first shed and clears only above 75
-- (:15, :672-673).
local ALARM_CLEAR_ABOVE = 75

-- A box speaks when a flag of its report turns, when the cell fills or empties,
-- and otherwise once per this many percent: ten times over a whole charge.
local SAY_STEP_PERCENT = 10

local ANSWER_FIELDS: { [string]: boolean } = { gates = true, alarm = true, say = true }
table.freeze(ANSWER_FIELDS)

-- The rungs against lib/load_classes.luau, once at load: a class with
-- no rung would never be thrown and a rung naming no class is a line
-- nothing reads, so either refuses the file. Returns the first shed.
local function checked_first_shed(): number
    local first = 0
    for _, class in load_classes.power do
        local rung = RUNGS[class]
        if rung == nil then
            error("lib/power/area_power_program.luau: load class " .. class .. " has no ladder rung")
        end
        first = math.max(first, rung)
    end
    for class in RUNGS do
        if table.find(load_classes.power, class) == nil then
            error("lib/power/area_power_program.luau: ladder rung " .. class .. " names no load class")
        end
    end
    return first
end
local FIRST_SHED = checked_first_shed()

local CLASS_FIELDS: { [string]: boolean } = {}
for _, class in load_classes.power do
    CLASS_FIELDS[class] = true
end
table.freeze(CLASS_FIELDS)

-- The stock answer, for a box whose program gave none.
local function stock_ladder(facts: PowerFacts): PowerAnswer
    local percent = facts.percent
    local gates: { [string]: boolean } = {}
    for _, class in load_classes.power do
        gates[class] = percent >= RUNGS[class]
    end
    return {
        gates = gates,
        alarm = facts.tripped
            or percent < FIRST_SHED
            or (facts.alarm and percent <= ALARM_CLEAR_ABOVE),
        say = true,
    }
end

-- The whole answer, or nil: a missing class, a word too many or anything but a
-- bool refuses all of it.
local function check_answer(value: unknown): PowerAnswer?
    if not guest_plan.fields(value, ANSWER_FIELDS) then
        return nil
    end
    local answer = value :: { [string]: unknown }
    local alarm, say = answer.alarm, answer.say
    if
        type(alarm) ~= "boolean"
        or type(say) ~= "boolean"
        or not guest_plan.fields(answer.gates, CLASS_FIELDS)
    then
        return nil
    end
    local thrown = answer.gates :: { [string]: unknown }
    local gates: { [string]: boolean } = {}
    for _, class in load_classes.power do
        local on = thrown[class]
        if type(on) ~= "boolean" then
            return nil
        end
        gates[class] = on
    end
    return { gates = gates, alarm = alarm, say = say }
end

-- What `box` should do about `facts`, and the Advice to hand back next time.
function area_power_program.ask(
    last: PowerAdvice?,
    box: Handle,
    facts: PowerFacts
): (PowerAnswer, PowerAdvice)
    local advice = program_advice.ask(last, {
        machine = box,
        slot = area_power_program.SLOT,
        name = "power",
        reading = {
            percent = facts.percent,
            charging = facts.charging,
            tripped = facts.tripped,
            low = facts.low,
            alarm = facts.alarm,
            gates = facts.gates,
        },
        check = check_answer,
        fault_field = area_power_program.FAULT,
    })
    return advice.answer or stock_ladder(facts), advice
end

local function same_flags(a: netmsg.PowerReport, b: netmsg.PowerReport): boolean
    return a.charging == b.charging and a.low == b.low and a.tripped == b.tripped
end

local function worth_saying(said: netmsg.PowerReport?, report: netmsg.PowerReport): boolean
    if said == nil or not same_flags(said, report) then
        return true
    end
    local moved = math.abs(report.percent - said.percent)
    return moved >= SAY_STEP_PERCENT
        or (moved > 0 and (report.percent == 0 or report.percent == 100))
end

-- Takes down how a networked box stands and keeps that as the message its
-- network hears if the box loses power, whatever `say` is. Nothing is sent here:
-- one electrical pass can turn a flag on every box of a station at once.
function area_power_program.note(voice: PowerVoice, box: Handle, facts: PowerFacts, say: boolean): ()
    local report = netmsg.power_report(facts)
    local last = voice.report
    if last == nil or last.percent ~= report.percent or not same_flags(last, report) then
        sim.link.set_last_message({ subject = box, payload = report })
    end
    voice.report, voice.say = report, say
end

-- Sends the noted report if its network has not heard as much. The box sweep
-- calls it, and its pages are the limit on how many boxes speak in a tick. A box
-- off the air or alone on it stays owing.
function area_power_program.speak(voice: PowerVoice, box: Handle): ()
    local report = voice.report
    if report == nil or not voice.say or not worth_saying(voice.said, report) then
        return
    end
    local link = sim.link_state(box)
    if link == nil or link.suspended or #sim.query.link_reach(box) == 0 then
        voice.said = nil
        return
    end
    sim.link.emit({ subject = box, payload = report })
    voice.said = report
end

function area_power_program.register(): ()
    sim.define("entity_field", area_power_program.FAULT, { schema = "bool", replicate = "server" })
end

return area_power_program
