local turbine = require("@lib/power/turbine")
local progress = require("@lib/power/turbine_progress")
local turbine_parts = require("@lib/power/turbine_parts")

-- The turbine's run record, kept in the rotor's one `RUN` var, and the
-- reads both the console's switch (lib/power/turbine_run.luau) and the
-- sections' turns (lib/power/steam_turbine_turns.luau) make of a line: its
-- link, its parts' ratings and efficiencies, the intake's air.
local turbine_record = {}

-- The switch, the wear and the pass clock. `beat` is the tick of the rotor's last check.
export type RunRecord = {
    active: boolean,
    run: number,
    rpm: number,
    power_w: number,
    damage: number,
    intake: number,
    alarm_tick: number,
    epoch: number,
    beat: number,
}

export type PassRecord = progress.PassRecord

turbine_record.RUN = progress.RUN
turbine_record.PASS = progress.PASS
turbine_record.read_pass = progress.read
turbine_record.save_pass = progress.save
turbine_record.touch = progress.touch
turbine_record.MESSAGE = "lunatic/tfs:lib.turbine_run."

-- SSmachines fires every 2 s (code/controllers/subsystem/machines.dm:7).
turbine_record.PASS_SECONDS = 2
-- The intake regulator starts at 0.5 (turbine.dm:293).
local INTAKE_DEFAULT = 0.5
-- `get_turbine_integrity`: damage against 500 (turbine.dm:623).
local INTEGRITY_RATING = 500
-- Pack-tuned: a run whose rotor has not checked in this many passes has
-- lost its turns (docs/power/steam-turbine.md).
local STALL_PASSES = 2

-- DM's `round(x, step)`: the nearest multiple of `step`.
local function round_to(x: number, step: number): number
    return ((x / step + 0.5) // 1) * step
end
turbine_record.round_to = round_to

local function read_num(value: unknown, default: number): number
    if type(value) == "number" then
        return value
    end
    return tonumber(value) or default
end

local function read(rotor: Handle): RunRecord
    local stored = sim.field.get(rotor, turbine_record.RUN)
    if type(stored) ~= "table" then
        return {
            active = false,
            run = 0,
            rpm = 0,
            power_w = 0,
            damage = 0,
            intake = INTAKE_DEFAULT,
            alarm_tick = 0,
            epoch = 0,
            beat = 0,
        }
    end
    return {
        active = stored.active == true,
        run = read_num(stored.run, 0),
        rpm = read_num(stored.rpm, 0),
        power_w = read_num(stored.power_w, 0),
        damage = read_num(stored.damage, 0),
        intake = read_num(stored.intake, INTAKE_DEFAULT),
        alarm_tick = read_num(stored.alarm_tick, 0),
        epoch = read_num(stored.epoch, 0),
        beat = read_num(stored.beat, 0),
    }
end
turbine_record.read = read

local function save(rotor: Handle, record: RunRecord): ()
    sim.field.set({
        entity = rotor,
        key = turbine_record.RUN,
        value = {
            active = record.active,
            intake = record.intake,
            run = record.run,
            rpm = record.rpm,
            power_w = record.power_w,
            damage = record.damage,
            alarm_tick = record.alarm_tick,
            epoch = record.epoch,
            beat = record.beat,
        },
    })
end
turbine_record.save = save

-- An active run whose stages stopped making progress: its turns are gone (a
-- transfer of the body that threw the switch cancels them; the engine's
-- docs/luau-api/runtime.md), so it neither turns nor holds the switch.
function turbine_record.stalled(rotor: Handle, record: RunRecord): boolean
    local period = sim.ticks(turbine_record.PASS_SECONDS)
    local heartbeat = progress.read(rotor).progress
    return record.active and sim.tick() - heartbeat > STALL_PASSES * period
end

-- The live record for the loop numbered `run`, if it is still running.
function turbine_record.current(rotor: Handle, run: number): RunRecord?
    if not rotor.alive then
        return nil
    end
    local record = read(rotor)
    return if record.active and record.run == run then record else nil
end

-- `get_turbine_integrity`, percent (turbine.dm:620-623).
function turbine_record.integrity(damage: number): number
    local pct = round_to(100 - damage / INTEGRITY_RATING * 100, 0.01)
    return if pct > 0 then pct else 0
end

-- The inspected endpoints of a linked line. Use them in the current
-- operation only. A section may be replaced while a task sleeps.
function turbine_record.linked_ends(rotor: Handle): (Handle?, Handle?)
    if sim.field.get(rotor, turbine.LINKED) ~= true then
        return nil, nil
    end
    local _, inlet, outlet = turbine.inspect(rotor)
    return inlet, outlet
end

-- A read-only test. turbine.connected also clears a stale flag.
function turbine_record.linked(rotor: Handle): boolean
    return turbine_record.linked_ends(rotor) ~= nil
end

local function part_of(section: Handle): PartSlotView?
    local slots = section.components
    return if slots ~= nil then slots[1] else nil
end

-- The parts' mean rated rpm and temperature over the three sockets
-- (`activate_parts`, turbine.dm:568-569); zero with no line to read.
function turbine_record.ratings(rotor: Handle, compressor: Handle?, outlet: Handle?): (number, number)
    if compressor == nil or outlet == nil then
        return 0, 0
    end
    local p1, p2, p3 = part_of(compressor), part_of(rotor), part_of(outlet)
    if p1 == nil or p2 == nil or p3 == nil then
        return 0, 0
    end
    local t1, t2, t3 = p1.tier, p2.tier, p3.tier
    local rpm = turbine_parts.max_rpm(t1) + turbine_parts.max_rpm(t2) + turbine_parts.max_rpm(t3)
    local kelvin = turbine_parts.max_temperature_k(t1)
        + turbine_parts.max_temperature_k(t2)
        + turbine_parts.max_temperature_k(t3)
    return rpm / 3, kelvin / 3
end

function turbine_record.efficiency(section: Handle?): number
    local part = if section ~= nil then part_of(section) else nil
    return if part ~= nil then part.efficiency else 0
end

-- How hot the gas behind the inlet is (`compress_gases`, turbine.dm:319);
-- zero for no gas, whatever condensed matter lies there.
function turbine_record.intake_k(inlet: Handle?): number
    local tile = if inlet ~= nil then turbine.along(inlet, -1) else nil
    local reading = if tile ~= nil then sim.matter_read(tile.matter) else nil
    if reading == nil then
        return 0
    end
    for _, row in reading.contents do
        if (row.gas or 0) > 0 then
            return reading.temp_k
        end
    end
    return 0
end

local function dress_one(section: Handle?, state: string): ()
    local now = if section ~= nil and section.alive then section.state else nil
    if now ~= state and (now == turbine.CLOSED or now == turbine.RUNNING) then
        sim.appearance.set_state({ entity = section :: Handle, state = state })
    end
end

-- Moves shut or turning sections into `state`; an open panel keeps its own.
function turbine_record.dress(sections: { Handle? }, state: string): ()
    for _, section in sections do
        dress_one(section, state)
    end
end

-- `deactivate_parts` (turbine.dm:575-586): off, still, and dressed shut.
-- The rotor's own change into `closed` takes its watts off, anchored where
-- it stands (lib/power/turbine_run.luau `on_section_changed`).
function turbine_record.halt(rotor: Handle, record: RunRecord): ()
    record.active = false
    record.rpm = 0
    record.power_w = 0
    save(rotor, record)
    sim.field.clear({ entity = rotor, key = turbine.STEAM_STATE })
    local compressor, outlet = turbine.ends(rotor)
    dress_one(compressor, turbine.CLOSED)
    dress_one(rotor, turbine.CLOSED)
    dress_one(outlet, turbine.CLOSED)
end

return turbine_record
