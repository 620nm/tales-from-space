local gas_turbine = require("@lib/power/gas_turbine")
local stages = require("@lib/power/gas_turbine_stages")
local progress = require("@lib/power/gas_turbine_progress")
local turbine_parts = require("@lib/power/turbine_parts")

-- The gas turbine's run record, kept in the rotor's one `RUN` var, and the
-- reads both the console's switch (lib/power/gas_turbine_run.luau) and the
-- sections' turns (lib/power/gas_turbine_turns.luau) make of a line: its
-- link, its parts' ratings and efficiencies, the intake's air.
local gas_turbine_record = {}

-- The switch, the wear, the pass clock and the works one section's turn
-- hands the next. `beat` is the tick of the rotor's last check.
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
    compressor_work: number,
    compressor_kpa: number,
    turbine_work: number,
}

export type PassRecord = progress.PassRecord

gas_turbine_record.RUN = progress.RUN
gas_turbine_record.PASS = progress.PASS
gas_turbine_record.read_pass = progress.read
gas_turbine_record.save_pass = progress.save
gas_turbine_record.touch = progress.touch
gas_turbine_record.MESSAGE = "lunatic/tfs:lib.gas_turbine_run."

-- SSmachines fires every 2 s (code/controllers/subsystem/machines.dm:7).
gas_turbine_record.PASS_SECONDS = 2
-- The intake regulator starts at 0.5 (turbine.dm:293).
local INTAKE_DEFAULT = 0.5
-- `get_turbine_integrity`: damage against 500 (turbine.dm:623).
local INTEGRITY_RATING = 500
-- Pack-tuned: a run whose rotor has not checked in this many passes has
-- lost its turns (docs/power/gas-turbine.md).
local STALL_PASSES = 2

local function read_num(value: unknown, default: number): number
    if type(value) == "number" then
        return value
    end
    return tonumber(value) or default
end

local function read(rotor: Handle): RunRecord
    local stored = sim.field.get(rotor, gas_turbine_record.RUN)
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
            compressor_work = 0,
            compressor_kpa = 0,
            turbine_work = 0,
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
        compressor_work = read_num(stored.compressor_work, 0),
        compressor_kpa = read_num(stored.compressor_kpa, 0),
        turbine_work = read_num(stored.turbine_work, 0),
    }
end
gas_turbine_record.read = read

local function save(rotor: Handle, record: RunRecord): ()
    sim.field.set({
        entity = rotor,
        key = gas_turbine_record.RUN,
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
            compressor_work = record.compressor_work,
            compressor_kpa = record.compressor_kpa,
            turbine_work = record.turbine_work,
        },
    })
end
gas_turbine_record.save = save

-- An active run whose stages stopped making progress: its turns are gone (a
-- transfer of the body that threw the switch cancels them; the engine's
-- docs/luau-api/runtime.md), so it neither turns nor holds the switch.
function gas_turbine_record.stalled(rotor: Handle, record: RunRecord): boolean
    local period = sim.ticks(gas_turbine_record.PASS_SECONDS)
    local heartbeat = progress.read(rotor).progress
    return record.active and sim.tick() - heartbeat > STALL_PASSES * period
end

-- Whether the loop numbered `run` is still the one running.
function gas_turbine_record.current(rotor: Handle, run: number): boolean
    if not rotor.alive then
        return false
    end
    local record = read(rotor)
    return record.active and record.run == run
end

-- `get_turbine_integrity`, percent (turbine.dm:620-623).
function gas_turbine_record.integrity(damage: number): number
    local pct = stages.round_to(100 - damage / INTEGRITY_RATING * 100, 0.01)
    return if pct > 0 then pct else 0
end

-- Whether the rotor's line is linked and still whole, read without writing;
-- `gas_turbine.connected` clears a stale flag once it is found broken.
function gas_turbine_record.linked(rotor: Handle): boolean
    return sim.field.get(rotor, gas_turbine.LINKED) == true and gas_turbine.inspect(rotor) == nil
end

local function part_of(section: Handle): PartSlotView?
    local slots = section.components
    return if slots ~= nil then slots[1] else nil
end

-- The parts' mean rated rpm and temperature over the three sockets
-- (`activate_parts`, turbine.dm:568-569); zero with no line to read.
function gas_turbine_record.ratings(rotor: Handle): (number, number)
    local compressor, outlet = gas_turbine.ends(rotor)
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

function gas_turbine_record.efficiency(section: Handle?): number
    local part = if section ~= nil then part_of(section) else nil
    return if part ~= nil then part.efficiency else 0
end

local function air_at(tile: TileAddress?): stages.GasRead?
    local reading = if tile ~= nil then sim.matter_read(tile.matter) else nil
    return if reading ~= nil then stages.gas_read(reading) else nil
end
gas_turbine_record.air_at = air_at

-- The air behind the compressor (`compress_gases`, turbine.dm:319).
function gas_turbine_record.intake_air(compressor: Handle?): stages.GasRead?
    if compressor == nil then
        return nil
    end
    return air_at(gas_turbine.along(compressor, -1))
end

local function dress_one(section: Handle?, state: string): ()
    local now = if section ~= nil and section.alive then section.state else nil
    if now ~= state and (now == gas_turbine.CLOSED or now == gas_turbine.RUNNING) then
        sim.appearance.set_state({ entity = section :: Handle, state = state })
    end
end

-- Moves shut or turning sections into `state`; an open panel keeps its own.
function gas_turbine_record.dress(sections: { Handle? }, state: string): ()
    for _, section in sections do
        dress_one(section, state)
    end
end

-- `deactivate_parts` (turbine.dm:575-586): off, still, and dressed shut.
-- The rotor's own change into `closed` takes its watts off, anchored where
-- it stands (lib/power/gas_turbine_run.luau `on_section_changed`).
function gas_turbine_record.halt(rotor: Handle, record: RunRecord): ()
    record.active = false
    record.rpm = 0
    record.power_w = 0
    save(rotor, record)
    if gas_turbine.is_steam(rotor) then
        sim.field.clear({ entity = rotor, key = gas_turbine.STEAM_STATE })
    end
    local compressor, outlet = gas_turbine.ends(rotor)
    dress_one(compressor, gas_turbine.CLOSED)
    dress_one(rotor, gas_turbine.CLOSED)
    dress_one(outlet, gas_turbine.CLOSED)
end

return gas_turbine_record
