-- How a pack runs the guest program loaded in one of a machine's program
-- slots.
--
-- The engine owns the binding: which file a slot runs, the compiled program
-- and the counters. Each run here reads the live binding (a save recompiles
-- in place, so a cached handle would run old source) and is attributed to the
-- slot, so its ledger rows name the machine.
--
-- What happens when nothing ran is the caller's: fail open where delivery
-- matters more than the script (lib/radio_relay.luau), stop where it does not
-- (lib/controller.luau).
local program_slot = {}

-- What one run came to. `empty` is a slot with no program or an id the machine
-- does not declare, `throttled` a tick whose runs are spent, `faulted` every
-- other failure. Only `ran` carries the guest's answer, unchecked.
export type RunOutcome =
    { outcome: "ran", value: unknown }
    | { outcome: "empty" }
    | { outcome: "faulted" }
    | { outcome: "throttled" }

-- `memory = true` hands the guest `mem`, the machine's own store. A machine
-- that never asks never opens one, and stores are limited pack-wide.
export type RunOptions = { memory: boolean? }

type SharedRun = { program: DislProgram, outcome: RunOutcome }

-- Tables nested deeper than this in a shared run's inputs are not compared.
local MAX_INPUT_DEPTH = 8

-- The runs of `shared_tick` by program name and inputs, each a short list of
-- programs whose names collide. Dropped when the tick changes; losing it only
-- costs a run.
local shared_runs: { [string]: { SharedRun } } = {}
local shared_tick = -1

local function execute(
    machine: Handle,
    id: string,
    program: DislProgram,
    env: { [string]: unknown }
): RunOutcome
    local result = sim.disl.run(program, env, {
        program_slot = { machine = machine, id = id },
    })
    if result.ok then
        return { outcome = "ran", value = result.value }
    elseif result.fault == "throttled" then
        return { outcome = "throttled" }
    end
    return { outcome = "faulted" }
end

-- Appends one exact spelling of plain data to `out`, the same for equal data
-- whatever order its keys went in. False for a value with no such spelling.
local function spell(value: unknown, out: { string }, depth: number): boolean
    if type(value) == "string" then
        out[#out + 1] = "s" .. #value .. ":" .. value
        return true
    elseif type(value) == "number" then
        out[#out + 1] = "n" .. tostring(value) .. ";"
        return true
    elseif type(value) == "boolean" then
        out[#out + 1] = if value then "t" else "f"
        return true
    elseif type(value) ~= "table" or depth > MAX_INPUT_DEPTH then
        return false
    end
    local names: { string } = {}
    local children: { [string]: unknown } = {}
    for key, child in value :: { [unknown]: unknown } do
        local name: string
        if type(key) == "string" then
            name = "s" .. #key .. ":" .. key
        elseif type(key) == "number" then
            name = "n" .. tostring(key) .. ";"
        else
            return false
        end
        names[#names + 1] = name
        children[name] = child
    end
    table.sort(names)
    out[#out + 1] = "{"
    for _, name in names do
        out[#out + 1] = name
        if not spell(children[name], out, depth + 1) then
            return false
        end
    end
    out[#out + 1] = "}"
    return true
end

-- Runs the program in slot `id` of `machine` over `env`, plain data only (a
-- Handle cannot cross; the engine's docs/luau-api/disl.md). Sets `env.mem`
-- when memory is asked for.
function program_slot.run(
    machine: Handle,
    id: string,
    env: { [string]: unknown },
    options: RunOptions?
): RunOutcome
    local program = sim.disl.slot_program(machine, id)
    if program == nil then
        return { outcome = "empty" }
    end
    if options ~= nil and options.memory then
        env.mem = sim.disl.mem(machine)
    end
    return execute(machine, id, program, env)
end

-- The same for a program that keeps no memory: within a tick, machines with an
-- equal program and equal inputs share one run and its outcome, a fault
-- included. The run, its counters and its ledger row belong to the first
-- machine to ask. A program that draws random numbers gives every sharer the
-- same draw. The answer is one table all of them hold: read it, never write it.
function program_slot.run_shared(
    machine: Handle,
    id: string,
    env: { [string]: unknown }
): RunOutcome
    local program = sim.disl.slot_program(machine, id)
    if program == nil then
        return { outcome = "empty" }
    end
    local now = sim.tick()
    if now ~= shared_tick then
        shared_tick = now
        shared_runs = {}
    end
    -- A program's name is a short form of its hash: it finds the row, and
    -- only `==` says the program is the same one.
    local parts = { tostring(program) }
    if not spell(env, parts, 0) then
        return execute(machine, id, program, env)
    end
    local key = table.concat(parts)
    local rows = shared_runs[key]
    if rows == nil then
        rows = {}
        shared_runs[key] = rows
    end
    for _, row in rows do
        if row.program == program then
            return row.outcome
        end
    end
    local outcome = execute(machine, id, program, env)
    rows[#rows + 1] = { program = program, outcome = outcome }
    return outcome
end

return program_slot
