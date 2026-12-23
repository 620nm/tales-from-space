-- When a machine asks the program in one of its slots what to do about a
-- reading, and what holds between askings. The program is asked when the reading
-- or the program itself changed, never on every pass, and its last answer
-- stands until then.
--
-- The program advises and its machine decides: `check` admits the whole answer or
-- none of it, and an Advice with no answer is its machine's to fill with stock's.
local program_slot = require("@lib/program_slot")

local program_advice = {}

export type Advice<Answer> = {
    program: DislProgram?,
    reading: { [string]: unknown },
    -- The program's checked answer; nil for an empty slot, a fault or a refused
    -- answer, and for a program never yet run.
    answer: Answer?,
    -- The tick's runs were spent, so `answer` is an older reading's: ask again.
    throttled: boolean,
}

export type Question<Answer> = {
    machine: Handle,
    slot: string,
    -- The global the program reads `reading` under.
    name: string,
    -- Plain data, a table the caller never writes again.
    reading: { [string]: unknown },
    check: (value: unknown) -> Answer?,
    -- A bool entity field, true while the program's last run was no use.
    fault_field: string,
}

-- Whether two readings say the same. Both name the same fields.
local function same_reading(a: unknown, b: unknown): boolean
    if type(a) ~= "table" or type(b) ~= "table" then
        return a == b
    end
    local other = b :: { [unknown]: unknown }
    for key, value in a :: { [unknown]: unknown } do
        if not same_reading(value, other[key]) then
            return false
        end
    end
    return true
end

-- What the program says of `question.reading`. `last` is this machine's previous
-- Advice, returned as it is when nothing changed. The guest also reads
-- `event.kind`: `start` on a program's first run here, `change` after it.
function program_advice.ask<Answer>(last: Advice<Answer>?, question: Question<Answer>): Advice<Answer>
    local machine = question.machine
    local program = sim.disl.slot_program(machine, question.slot)
    local started = last ~= nil and last.program == program
    if last ~= nil and started and not last.throttled and same_reading(last.reading, question.reading) then
        return last
    end
    local env: { [string]: unknown } = {
        event = { kind = if started then "change" else "start" },
    }
    env[question.name] = question.reading
    local result = program_slot.run_shared(machine, question.slot, env)
    if result.outcome == "throttled" then
        return {
            program = if last ~= nil then last.program else nil,
            reading = question.reading,
            answer = if last ~= nil then last.answer else nil,
            throttled = true,
        }
    end
    local answer = if result.outcome == "ran" then question.check(result.value) else nil
    local faulted = answer == nil and result.outcome ~= "empty"
    if (sim.field.get(machine, question.fault_field) == true) ~= faulted then
        if faulted then
            sim.field.set({ entity = machine, key = question.fault_field, value = true })
        else
            sim.field.clear({ entity = machine, key = question.fault_field })
        end
    end
    return { program = program, reading = question.reading, answer = answer, throttled = false }
end

-- Whether `last` no longer speaks for the program now in the slot, or never
-- spoke for its reading.
function program_advice.stale<Answer>(last: Advice<Answer>?, machine: Handle, slot: string): boolean
    return last == nil or last.throttled or last.program ~= sim.disl.slot_program(machine, slot)
end

return program_advice
