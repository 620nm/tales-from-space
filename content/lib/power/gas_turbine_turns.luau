local blast = require("@lib/blast")
local radio = require("@lib/radio")
local gas_turbine = require("@lib/power/gas_turbine")
local record_lib = require("@lib/power/gas_turbine_record")
local stages = require("@lib/power/gas_turbine_stages")
local steam_turns = require("@lib/power/steam_turbine_turns")
local turbine_parts = require("@lib/power/turbine_parts")

-- The gas turbine's pass, tg's `core_rotor/process` (turbine.dm:625-685),
-- split over one task per section. Each is spawned from that section's own
-- change into `running`, so it is anchored on its tile and moves only the
-- gas beside it; each takes its turn a tick apart in flow order, so every
-- turn reads what the last one moved. The run record is
-- lib/power/gas_turbine_record.luau; the arithmetic, gas_turbine_stages.
local gas_turbine_turns = {}

type RunRecord = record_lib.RunRecord
type PassStage = "compressor" | "turbine" | "outlet"

local read, save, halt = record_lib.read, record_lib.save, record_lib.halt
local read_pass, save_pass = record_lib.read_pass, record_lib.save_pass
local current, ratings = record_lib.current, record_lib.ratings
local efficiency, air_at = record_lib.efficiency, record_lib.air_at

-- Each section's tick within a pass: the rotor's check, then the gas.
local CHECK_PHASE = 0
local COMPRESS_PHASE = 1
local ROTOR_PHASE = 2
local TURBINE_PHASE = 3
local EXPEL_PHASE = 4
-- code/__DEFINES/turbine_defines.dm:14-18.
local MAX_DAMAGE_PER_PASS = 10
local DAMAGE_HEALING = 2
local ALARM_START = 15
-- The damage curve: `round(log(90, max(dT, 1)), 0.5) * 0.5` (turbine.dm:636-637).
local DAMAGE_LOG_BASE = 90
local DAMAGE_ROUNDING = 0.5
local DAMAGE_SCALE = 0.5
-- An alarm sounds on a jump of this much in one pass (turbine.dm:642).
local ALARM_JUMP = 2
-- The alarm's cooldown floor, seconds (turbine.dm:643).
local ALARM_MIN_SECONDS = 5
-- The alarm goes out on the engineering channel (turbine.dm:661).
local ALARM_CHANNEL = radio.channels.engineering
-- tg's engine_alert1, heard 30 tiles out at full volume (turbine.dm:662;
-- content/sounds.luau).
local ALARM_SOUND = "engine_alert1"
-- Pack-tuned: how far the failure is heard; tg says nothing at a failure.
local FAILURE_RADIUS = 7
-- The rotor's watts are leased for this many passes and renewed every pass:
-- turns canceled outright (a quarantine, a transfer) stop renewing them,
-- and the grid loses them unattended, a missed pass to spare.
local OUTPUT_HOLD_PASSES = 3
local OUTPUT_HOLD_SECONDS = OUTPUT_HOLD_PASSES * record_lib.PASS_SECONDS

local function transfer_progress(rotor: Handle, run: number): stages.TransferProgress
    return { rotor = rotor, run = run, hold_s = OUTPUT_HOLD_SECONDS }
end

-- The failure's blast grows with the shaft's speed (turbine.dm:646-659):
-- each band answers below `below` times TURBINE_MAX_BASE_RPM (the tier-one
-- rating, turbine_parts.max_rpm). tg sets off nothing at or past the last
-- band's limit; here a rotor that fast takes the last band's blast instead.
type BlastBand = { below: number, size: blast.BlastSize }
local BLAST_BANDS: { BlastBand } = {
    { below = 1, size = { devastation = 0, heavy = 1, light = 4 } },
    { below = 2.5, size = { devastation = 0, heavy = 2, light = 6 } },
    { below = 2.5 * 2.5, size = { devastation = 1, heavy = 3, light = 7 } },
    { below = 2.5 * 2.5 * 2.5, size = { devastation = 2, heavy = 5, light = 7 } },
}

-- The failure's blast for a shaft turning at `rpm`.
local function failure_blast(rpm: number): blast.BlastSize
    local base = turbine_parts.max_rpm(1)
    for _, band in BLAST_BANDS do
        if rpm < band.below * base then
            return band.size
        end
    end
    return BLAST_BANDS[#BLAST_BANDS].size
end

-- Takes the rotor's watts off the grid and ends their lease.
local function zero(rotor: Handle): ()
    sim.property.set({ subject = rotor, values = { output_w = 0 } })
end
gas_turbine_turns.zero = zero

type Placeholders = { [string]: boolean | number | string | Quantity }

local function shout(rotor: Handle, key: string, values: Placeholders): ()
    local at = rotor.tile
    if at == nil then
        return
    end
    sim.message.broadcast({
        at = at,
        radius = FAILURE_RADIUS,
        message = sim.msg(record_lib.MESSAGE .. key, values),
    })
end

-- The damage alarm (turbine.dm:661-662): the rotor speaks on the
-- engineering channel, its `damage_alarm` line, and sounds its alert.
local function alarm(rotor: Handle, integrity: number): ()
    sim.radio.say({
        speaker = rotor,
        channel = ALARM_CHANNEL,
        text = sim.msg(record_lib.MESSAGE .. "damage_alarm", {
            integrity = sim.qty(integrity, "percent", { decimals = 2 }),
        }),
    })
    local at = rotor.tile
    if at ~= nil then
        sim.sound.play({ sound = ALARM_SOUND, at = at })
    end
end

-- Sleeps to the next pass's `phase` tick after `epoch`, so the three
-- sections' tasks take their turns in flow order whatever order they wake.
local function sleep_to(epoch: number, phase: number): ()
    local period = sim.ticks(record_lib.PASS_SECONDS)
    local now = sim.tick()
    local raw_pass = (now - epoch - phase) // period + 1
    local pass = if raw_pass > 1 then raw_pass else 1
    sim.sleep(sim.seconds(epoch + pass * period + phase - now))
end

local function sections_present(rotor: Handle): boolean
    local compressor, outlet = gas_turbine.ends(rotor)
    return compressor ~= nil and outlet ~= nil
end

local function await_pass(rotor: Handle, run: number, stage: PassStage): boolean
    while current(rotor, run) do
        if not sections_present(rotor) then
            return false
        end
        local record = read(rotor)
        local passes = read_pass(rotor)
        local completed = if stage == "compressor"
            then passes.compressor
            elseif stage == "turbine" then passes.turbine
            else passes.outlet
        if completed == record.beat then
            return true
        end
        sim.sleep(sim.seconds(1))
    end
    return false
end

-- Damage off the intake temperature, the alarm and the failure
-- (turbine.dm:634-662). Answers false when the rotor failed.
local function wear(rotor: Handle, record: RunRecord, intake_k: number, max_k: number): boolean
    local archived = record.damage
    local difference = intake_k - max_k
    local curve = math.log(if difference > 1 then difference else 1, DAMAGE_LOG_BASE)
    local done = stages.round_to(curve, DAMAGE_ROUNDING)
    local raw_damage = archived + done * DAMAGE_SCALE
    local damage = if raw_damage > 0 then raw_damage else 0
    local max_damage = archived + MAX_DAMAGE_PER_PASS
    if max_damage < damage then
        damage = max_damage
    end
    if difference < 0 then
        local healed = damage - DAMAGE_HEALING
        damage = if healed > 0 then healed else 0
    end
    record.damage = damage
    local now = sim.tick()
    if (damage - archived < ALARM_JUMP and damage <= ALARM_START) or now < record.alarm_tick then
        return true
    end
    -- DM's one-argument `round` is a floor (turbine.dm:643).
    local raw_cd = (ALARM_START - done) // 1
    local cooldown = if raw_cd > ALARM_MIN_SECONDS then raw_cd else ALARM_MIN_SECONDS
    record.alarm_tick = now + sim.ticks(cooldown)
    local integrity = record_lib.integrity(damage)
    if integrity > 0 then
        alarm(rotor, integrity)
        return true
    end
    -- The speed the blast is sized by, read before `halt` stills the shaft.
    -- The rotor shut takes its watts off (lib/power/gas_turbine_run.luau).
    local size = failure_blast(record.rpm)
    halt(rotor, record)
    shout(rotor, "failed", {})
    local at = rotor.tile
    if at ~= nil then
        blast.apply(at, size)
        blast.cast(at, size)
    end
    return false
end

-- Step 0 (turbine.dm:626-628) and the wear off the intake's heat, before
-- the compressor draws (:632-634); stamps the beat. False ends the loop;
-- a halt shuts the rotor, whose change takes its watts off.
local function check(rotor: Handle, record: RunRecord): boolean
    local compressor, outlet = gas_turbine.ends(rotor)
    local whole = compressor ~= nil and outlet ~= nil and record_lib.linked(rotor)
    if not whole then
        gas_turbine.connected(rotor)
        halt(rotor, record)
        return false
    end
    local inlet = record_lib.intake_air(compressor)
    local _, max_k = ratings(rotor)
    if not wear(rotor, record, if inlet ~= nil then inlet.temp_k else 0, max_k) then
        return false
    end
    record.beat = sim.tick()
    record.compressor_work = 0
    record.compressor_kpa = 0
    record.turbine_work = 0
    save(rotor, record)
    return true
end

-- The rotor's turns: the check, then compressor to rotor and rotor to outlet
-- (turbine.dm:666-668). A run the switch ended shut the rotor, whose
-- change took its watts off.
local function rotor_loop(rotor: Handle, run: number, epoch: number): ()
    while true do
        sleep_to(epoch, CHECK_PHASE)
        if not current(rotor, run) then
            return
        end
        if not await_pass(rotor, run, "outlet") then
            if current(rotor, run) then
                halt(rotor, read(rotor))
            end
            return
        end
        if not check(rotor, read(rotor)) then
            return
        end
        sleep_to(epoch, ROTOR_PHASE)
        if not current(rotor, run) then
            return
        end
        if not await_pass(rotor, run, "compressor") then
            if current(rotor, run) then
                halt(rotor, read(rotor))
            end
            return
        end
        local compressor, outlet = gas_turbine.ends(rotor)
        local held = if compressor ~= nil and outlet ~= nil
            then stages.read(compressor, rotor, outlet)
            else nil
        local rotor_work = 0
        local compressor_kpa = 0
        local pass = read(rotor).beat
        if held ~= nil and compressor ~= nil then
            local record = read(rotor)
            compressor_kpa = stages.floored_kpa(held.compressor)
            local remove = record.compressor_work
            rotor_work = stages.transfer(
                compressor,
                held.compressor,
                rotor,
                held.rotor,
                remove,
                1,
                transfer_progress(rotor, run)
            )
        end
        local record = read(rotor)
        if not current(rotor, run) or record.beat ~= pass then
            return
        end
        if not sections_present(rotor) then
            halt(rotor, record)
            return
        end
        record.compressor_kpa = compressor_kpa
        save(rotor, record)
        sleep_to(epoch, TURBINE_PHASE)
        if not current(rotor, run) then
            return
        end
        held = if compressor ~= nil and outlet ~= nil and compressor.alive and outlet.alive
            then stages.read(compressor, rotor, outlet)
            else nil
        local turbine_work = 0
        if held ~= nil and outlet ~= nil then
            local remove = if rotor_work < 0 then -rotor_work else rotor_work
            turbine_work = stages.transfer(
                rotor,
                held.rotor,
                outlet,
                held.outlet,
                remove,
                1,
                transfer_progress(rotor, run)
            )
        end
        record = read(rotor)
        if not current(rotor, run) or record.beat ~= pass then
            return
        end
        if not sections_present(rotor) then
            halt(rotor, record)
            return
        end
        record.turbine_work = turbine_work
        save(rotor, record)
        local passes = read_pass(rotor)
        passes.turbine = pass
        save_pass(rotor, passes)
        record_lib.touch(rotor, run, OUTPUT_HOLD_SECONDS)
    end
end

-- The compressor's turn: the intake tile into the compressor
-- (`compress_gases`, turbine.dm:313-331).
local function compressor_loop(compressor: Handle, rotor: Handle, run: number, epoch: number): ()
    local completed = epoch
    while true do
        sleep_to(epoch, COMPRESS_PHASE)
        if not compressor.alive then
            return
        end
        if not current(rotor, run) then
            if not rotor.alive then
                record_lib.dress({ compressor }, gas_turbine.CLOSED)
            end
            return
        end
        while current(rotor, run) and read(rotor).beat == completed do
            if not sections_present(rotor) then
                return
            end
            sim.sleep(sim.seconds(1))
        end
        if not current(rotor, run) or not sections_present(rotor) then
            return
        end
        local intake_tile = gas_turbine.along(compressor, -1)
        local inlet = air_at(intake_tile)
        local reading = sim.matter_read(compressor)
        local held = if reading ~= nil then stages.gas_read(reading) else nil
        local record = read(rotor)
        local pass = record.beat
        local work = 0
        if intake_tile ~= nil and inlet ~= nil and held ~= nil then
            work = stages.transfer(
                intake_tile.matter,
                inlet,
                compressor,
                held,
                0,
                record.intake,
                transfer_progress(rotor, run)
            )
        end
        record = read(rotor)
        if not compressor.alive or not current(rotor, run) or record.beat ~= pass then
            return
        end
        record.compressor_work = work
        save(rotor, record)
        local passes = read_pass(rotor)
        passes.compressor = pass
        save_pass(rotor, passes)
        record_lib.touch(rotor, run, OUTPUT_HOLD_SECONDS)
        completed = pass
    end
end

local GAS_PHASES: { "gas" | "liquid" | "solid" | "suspended" } = { "gas" }

-- Moves `moles` of the outlet's gas onto `tile`; false when refused, as
-- nothing left the outlet to spin the shaft.
local function expel(outlet: Handle, tile: TileAddress, moles: number): boolean
    local refused = sim.matter.transfer({
        from = outlet,
        to = tile.matter,
        amount = moles,
        phases = GAS_PHASES,
    })
    return refused == nil
end

-- The outlet's turn: the exhaust onto the tile ahead (`expel_gases`,
-- turbine.dm:363-379), then the shaft's rpm and the grid's watts
-- (:672-685), leased for `OUTPUT_HOLD_PASSES`. Nothing ejected is no rpm
-- and no power (:673-676).
local function outlet_loop(outlet: Handle, rotor: Handle, run: number, epoch: number): ()
    while true do
        sleep_to(epoch, EXPEL_PHASE)
        if not outlet.alive then
            return
        end
        if not current(rotor, run) then
            if not rotor.alive then
                record_lib.dress({ outlet }, gas_turbine.CLOSED)
            end
            return
        end
        if not await_pass(rotor, run, "turbine") then
            return
        end
        local record = read(rotor)
        local pass = record.beat
        local reading = sim.matter_read(outlet)
        local held = if reading ~= nil then stages.gas_read(reading) else nil
        local exhaust_tile = gas_turbine.along(outlet, 1)
        local exhaust = air_at(exhaust_tile)
        local ejected = if held ~= nil and exhaust ~= nil
            then stages.pump_moles(held, exhaust, held.pressure_kpa)
            else 0
        local rpm = 0
        if
            held ~= nil
            and exhaust_tile ~= nil
            and ejected > 0
            and expel(outlet, exhaust_tile, ejected)
        then
            local work = stages.ejected_work(
                ejected,
                held,
                record.compressor_kpa,
                record.compressor_work,
                record.turbine_work
            )
            local compressor = gas_turbine.ends(rotor)
            local max_rpm = ratings(rotor)
            local stator = efficiency(outlet)
            rpm = stages.rpm(work, efficiency(compressor), efficiency(rotor), stator, max_rpm)
        end
        record.rpm = rpm
        record.power_w = stages.watts(rpm)
        -- A refused output feeds nothing, so the record reads 0 W.
        local refused = sim.property.set({
            subject = rotor,
            values = { output_w = record.power_w },
            hold_s = OUTPUT_HOLD_SECONDS,
        })
        if refused ~= nil then
            record.power_w = 0
        end
        save(rotor, record)
        local passes = read_pass(rotor)
        passes.outlet = pass
        save_pass(rotor, passes)
        record_lib.touch(rotor, run, OUTPUT_HOLD_SECONDS)
    end
end

-- Spawns `section`'s task for the rotor's run numbered `run`, its passes
-- counted from `epoch`.
function gas_turbine_turns.spawn(section: Handle, rotor: Handle, run: number, epoch: number): ()
    if gas_turbine.is_steam(rotor) then
        steam_turns.spawn(section, rotor, run, epoch)
        return
    end
    local kind = section.base or section.prototype
    sim.spawn_task(section, function()
        if kind == gas_turbine.CORE then
            rotor_loop(rotor, run, epoch)
        elseif kind == gas_turbine.COMPRESSOR then
            compressor_loop(section, rotor, run, epoch)
        else
            outlet_loop(section, rotor, run, epoch)
        end
    end)
end

return gas_turbine_turns
