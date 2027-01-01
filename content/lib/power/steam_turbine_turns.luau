-- The Rankine steam turbine's 2-second operating pass, anchored per section:
--   tick 0 (steam_core):    verify line + thermal wear, stamp pass beat
--   tick 1 (steam_inlet):   admit pressure-driven steam from intake tile
--   tick 2 (steam_core):    forward steam from steam_inlet -> steam_core
--   tick 3 (steam_core):    forward steam from steam_core -> steam_exhaust
--   tick 4 (steam_exhaust): expel steam + condensate onto open exhaust tile,
--                           subtract extracted Rankine work from exhaust
--                           energy (First Law), and publish watts + RPM.
local areas = require("@lib/areas")
local blast = require("@lib/blast")
local radio = require("@lib/radio")
local turbine = require("@lib/power/turbine")
local record_lib = require("@lib/power/turbine_record")
local stages = require("@lib/power/steam_turbine_stages")
local turbine_parts = require("@lib/power/turbine_parts")

local steam_turbine_turns = {}

steam_turbine_turns.STATE = turbine.STEAM_STATE

type RunRecord = record_lib.RunRecord
type PassStage = "compressor" | "turbine" | "outlet"
type SteamState = {
    intake_kpa: number,
    intake_temp_k: number,
    exhaust_kpa: number,
    exhaust_temp_k: number,
}

local CHECK_PHASE = 0
local COMPRESS_PHASE = 1
local ROTOR_PHASE = 2
local TURBINE_PHASE = 3
local EXPEL_PHASE = 4

-- code/__DEFINES/turbine_defines.dm:14-18; the damage curve and the alarm
-- are turbine.dm:634-662, the blast bands :646-659.
local MAX_DAMAGE_PER_PASS = 10
local DAMAGE_HEALING = 2
local ALARM_START = 15
local DAMAGE_LOG_BASE = 90
local DAMAGE_ROUNDING = 0.5
local DAMAGE_SCALE = 0.5
local ALARM_JUMP = 2
local ALARM_MIN_SECONDS = 5
local ALARM_CHANNEL = radio.channels.engineering
local ALARM_SOUND = "engine_alert1"
local FAILURE_RADIUS = 7
local OUTPUT_HOLD_PASSES = 3
local OUTPUT_HOLD_SECONDS = OUTPUT_HOLD_PASSES * record_lib.PASS_SECONDS
local BLOCKED_KPA = 1e6

type BlastBand = { below: number, size: blast.BlastSize }
local BLAST_BANDS: { BlastBand } = table.freeze({
    { below = 1, size = { devastation = 0, heavy = 1, light = 4 } },
    { below = 2.5, size = { devastation = 0, heavy = 2, light = 6 } },
    { below = 2.5 * 2.5, size = { devastation = 1, heavy = 3, light = 7 } },
    { below = 2.5 * 2.5 * 2.5, size = { devastation = 2, heavy = 5, light = 7 } },
})

local GAS_PHASES: { "gas" | "liquid" | "solid" | "suspended" } = { "gas" }
local LIQUID_PHASES: { "gas" | "liquid" | "solid" | "suspended" } = { "liquid" }
local GAS_LIQUID_PHASES: { "gas" | "liquid" | "solid" | "suspended" } = { "gas", "liquid" }

local function read_num(value: unknown): number
    if type(value) == "number" then
        return value
    end
    return tonumber(value) or 0
end

local function read_steam_state(rotor: Handle): SteamState
    local stored = sim.field.get(rotor, steam_turbine_turns.STATE)
    if type(stored) ~= "table" then
        return { intake_kpa = 0, intake_temp_k = 0, exhaust_kpa = 0, exhaust_temp_k = 0 }
    end
    local fields = stored :: { [string]: unknown }
    return {
        intake_kpa = read_num(fields.intake_kpa),
        intake_temp_k = read_num(fields.intake_temp_k),
        exhaust_kpa = read_num(fields.exhaust_kpa),
        exhaust_temp_k = read_num(fields.exhaust_temp_k),
    }
end

local function save_steam_state(rotor: Handle, state: SteamState): ()
    sim.field.set({
        entity = rotor,
        key = steam_turbine_turns.STATE,
        value = {
            intake_kpa = state.intake_kpa,
            intake_temp_k = state.intake_temp_k,
            exhaust_kpa = state.exhaust_kpa,
            exhaust_temp_k = state.exhaust_temp_k,
        },
    })
end

local function sleep_to(epoch: number, phase: number): ()
    local period = sim.ticks(record_lib.PASS_SECONDS)
    local now = sim.tick()
    local raw_pass = (now - epoch - phase) // period + 1
    local pass = if raw_pass > 1 then raw_pass else 1
    sim.sleep(sim.seconds(epoch + pass * period + phase - now))
end

local function sections_present(rotor: Handle): boolean
    local inlet, outlet = turbine.ends(rotor)
    return inlet ~= nil and outlet ~= nil
end

local function await_pass(
    rotor: Handle,
    run: number,
    stage: PassStage,
    first: RunRecord?
): (RunRecord?, Handle?, Handle?)
    local record = first or record_lib.current(rotor, run)
    while record ~= nil do
        local inlet, outlet = turbine.ends(rotor)
        if inlet == nil or outlet == nil then
            -- Only the core shuts down an incomplete line. The exhaust
            -- waits for the turbine stage and can only end its own task.
            if stage ~= "turbine" then
                record_lib.halt(rotor, record)
            end
            return nil, nil, nil
        end
        local passes = record_lib.read_pass(rotor)
        local completed = if stage == "compressor"
            then passes.compressor
            elseif stage == "turbine" then passes.turbine
            else passes.outlet
        if completed == record.beat then
            return record, inlet, outlet
        end
        sim.sleep(sim.seconds(1))
        record = record_lib.current(rotor, run)
    end
    return nil, nil, nil
end

local function failure_blast(rpm: number): blast.BlastSize
    local base = turbine_parts.max_rpm(1)
    for _, band in BLAST_BANDS do
        if rpm < band.below * base then
            return band.size
        end
    end
    return BLAST_BANDS[#BLAST_BANDS].size
end

local function wear(rotor: Handle, record: RunRecord, intake_k: number, max_k: number): boolean
    local archived = record.damage
    local difference = intake_k - max_k
    local curve = math.log(if difference > 1 then difference else 1, DAMAGE_LOG_BASE)
    local done = record_lib.round_to(curve, DAMAGE_ROUNDING)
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
    local raw_cd = (ALARM_START - done) // 1
    local cooldown = if raw_cd > ALARM_MIN_SECONDS then raw_cd else ALARM_MIN_SECONDS
    record.alarm_tick = now + sim.ticks(cooldown)
    local integrity = record_lib.integrity(damage)
    if integrity > 0 then
        local integrity_qty = sim.qty(integrity, "percent", { decimals = 2 })
        local at = rotor.tile
        local room = if at ~= nil then areas.name(at) else nil
        local text = if room ~= nil
            then sim.msg(record_lib.MESSAGE .. "damage_alarm_in_area", {
                integrity = integrity_qty,
                area = room,
            })
            else sim.msg(record_lib.MESSAGE .. "damage_alarm", {
                integrity = integrity_qty,
            })
        sim.radio.say({
            speaker = rotor,
            channel = ALARM_CHANNEL,
            text = text,
        })
        if at ~= nil then
            sim.sound.play({ sound = ALARM_SOUND, at = at })
        end
        return true
    end
    local size = failure_blast(record.rpm)
    record_lib.halt(rotor, record)
    local at = rotor.tile
    if at ~= nil then
        local room = areas.name(at)
        local message = if room ~= nil
            then sim.msg(record_lib.MESSAGE .. "failed_in_area", { area = room })
            else sim.msg(record_lib.MESSAGE .. "failed", {})
        sim.message.broadcast({
            at = at,
            radius = FAILURE_RADIUS,
            message = message,
        })
        blast.apply(at, size, "steam_turbine")
        blast.cast(at, size)
    end
    return false
end

local function forward_all(from: Handle, to: MatterOwner | Handle): boolean
    local reading = sim.matter_read(from)
    if reading == nil then
        return false
    end
    local info = stages.read_matter(reading)
    local total = info.gas_moles + info.liquid_moles
    if total <= 0 then
        return false
    end
    local refused = sim.matter.transfer({
        from = from,
        to = to,
        amount = total,
        phases = GAS_LIQUID_PHASES,
    })
    return refused == nil
end

local function check(rotor: Handle, record: RunRecord, inlet: Handle, outlet: Handle): boolean
    if not turbine.linked_sections(rotor, inlet, outlet) then
        turbine.connected(rotor)
        record_lib.halt(rotor, record)
        return false
    end
    local _, max_k = record_lib.ratings(rotor, inlet, outlet)
    if not wear(rotor, record, record_lib.intake_k(inlet), max_k) then
        return false
    end
    record.beat = sim.tick()
    record_lib.save(rotor, record)
    return true
end

local function core_loop(rotor: Handle, run: number, epoch: number): ()
    while true do
        sleep_to(epoch, CHECK_PHASE)
        do
            local current, inlet, outlet = await_pass(rotor, run, "outlet", nil)
            if current == nil or inlet == nil or outlet == nil or not check(rotor, current, inlet, outlet) then
                return
            end
        end

        sleep_to(epoch, ROTOR_PHASE)
        local record, inlet, outlet = await_pass(rotor, run, "compressor", nil)
        if record == nil then
            return
        end
        local pass = record.beat
        if inlet ~= nil and inlet.alive then
            forward_all(inlet, rotor)
        end

        sleep_to(epoch, TURBINE_PHASE)
        record = record_lib.current(rotor, run)
        if record == nil then
            return
        end
        if not sections_present(rotor) then
            record_lib.halt(rotor, record)
            return
        end
        if outlet ~= nil and outlet.alive then
            forward_all(rotor, outlet)
        end
        record = record_lib.current(rotor, run)
        if record == nil or record.beat ~= pass then
            return
        end
        local passes = record_lib.read_pass(rotor)
        passes.turbine = pass
        record_lib.save_pass(rotor, passes)
        record_lib.touch(rotor, run, OUTPUT_HOLD_SECONDS)
    end
end

local function inlet_loop(inlet: Handle, rotor: Handle, run: number, epoch: number): ()
    local completed = epoch
    while true do
        sleep_to(epoch, COMPRESS_PHASE)
        if not inlet.alive then
            return
        end
        local record = record_lib.current(rotor, run)
        if record == nil then
            if not rotor.alive then
                record_lib.dress({ inlet }, turbine.CLOSED)
            end
            return
        end
        while record ~= nil and record.beat == completed do
            if not sections_present(rotor) then
                return
            end
            sim.sleep(sim.seconds(1))
            record = record_lib.current(rotor, run)
        end
        if record == nil or not sections_present(rotor) then
            return
        end
        local pass = record.beat
        local state = read_steam_state(rotor)
        local intake_tile = turbine.along(inlet, -1)
        local raw = if intake_tile ~= nil then sim.matter_read(intake_tile.matter) else nil
        if intake_tile ~= nil and raw ~= nil then
            local info = stages.read_matter(raw)
            state.intake_kpa = info.pressure_kpa
            state.intake_temp_k = info.temp_k
            local admitted = stages.admit_moles(info, state.exhaust_kpa, record.intake)
            if admitted > 0 then
                sim.matter.transfer({
                    from = intake_tile.matter,
                    to = inlet,
                    amount = admitted,
                    phases = GAS_PHASES,
                })
            end
        else
            state.intake_kpa = 0
            state.intake_temp_k = 0
        end
        if not inlet.alive then
            return
        end
        record = record_lib.current(rotor, run)
        if record == nil or record.beat ~= pass then
            return
        end
        save_steam_state(rotor, state)
        local passes = record_lib.read_pass(rotor)
        passes.compressor = pass
        record_lib.save_pass(rotor, passes)
        record_lib.touch(rotor, run, OUTPUT_HOLD_SECONDS)
        completed = pass
    end
end

local function exhaust_loop(outlet: Handle, rotor: Handle, run: number, epoch: number): ()
    while true do
        sleep_to(epoch, EXPEL_PHASE)
        if not outlet.alive then
            return
        end
        local record = record_lib.current(rotor, run)
        if record == nil then
            if not rotor.alive then
                record_lib.dress({ outlet }, turbine.CLOSED)
            end
            return
        end
        record = await_pass(rotor, run, "turbine", record)
        if record == nil then
            return
        end
        local pass = record.beat
        local state = read_steam_state(rotor)
        local exhaust_tile = turbine.along(outlet, 1)
        local raw_out = sim.matter_read(outlet)
        local raw_exh = if exhaust_tile ~= nil then sim.matter_read(exhaust_tile.matter) else nil
        local out_info = if raw_out ~= nil then stages.read_matter(raw_out) else nil
        local exh_info = if raw_exh ~= nil then stages.read_matter(raw_exh) else nil

        local can_exhaust = exhaust_tile ~= nil and exh_info ~= nil and exh_info.volume_l > 0
        local exhaust_kpa = if can_exhaust and exh_info ~= nil
            then exh_info.pressure_kpa
            else (if state.intake_kpa > BLOCKED_KPA then state.intake_kpa else BLOCKED_KPA)
        local exhaust_temp_k = if can_exhaust and exh_info ~= nil then exh_info.temp_k else 0
        state.exhaust_kpa = exhaust_kpa
        state.exhaust_temp_k = exhaust_temp_k
        save_steam_state(rotor, state)

        local power_w = 0
        local rpm = 0
        local hold_s = OUTPUT_HOLD_SECONDS
        if can_exhaust and exhaust_tile ~= nil and out_info ~= nil then
            local gas_moved = false
            if out_info.gas_moles > 0 then
                local gas_refused = sim.matter.transfer({
                    from = outlet,
                    to = exhaust_tile.matter,
                    amount = out_info.gas_moles,
                    phases = GAS_PHASES,
                })
                gas_moved = gas_refused == nil
            end
            if out_info.liquid_moles > 0 then
                sim.matter.transfer({
                    from = outlet,
                    to = exhaust_tile.matter,
                    amount = out_info.liquid_moles,
                    phases = LIQUID_PHASES,
                })
            end
            if gas_moved and out_info.steam_moles > 0 then
                local inlet, current_outlet = turbine.ends(rotor)
                local max_rpm = record_lib.ratings(rotor, inlet, current_outlet)
                local steam_temp_k = if state.intake_temp_k > 0
                    then (if state.intake_temp_k < out_info.temp_k then state.intake_temp_k else out_info.temp_k)
                    else out_info.temp_k
                local work = stages.rankine_work(
                    out_info.steam_moles,
                    state.intake_kpa,
                    steam_temp_k,
                    exhaust_kpa,
                    exhaust_temp_k,
                    record_lib.efficiency(inlet),
                    record_lib.efficiency(rotor),
                    record_lib.efficiency(outlet),
                    max_rpm,
                    record_lib.PASS_SECONDS
                )
                if work.extracted_j > 0 then
                    local raw_extra = math.ceil(work.extracted_j / 1e6) - 1
                    local extra_ticks = if raw_extra > 0 then raw_extra else 0
                    local period_ticks = sim.ticks(record_lib.PASS_SECONDS)
                    local raw_est = (EXPEL_PHASE + extra_ticks) // period_ticks + 1
                    local est_periods = if raw_est > 1 then raw_est else 1
                    local est_hold = (est_periods + 1) * record_lib.PASS_SECONDS
                    hold_s = if OUTPUT_HOLD_SECONDS > est_hold then OUTPUT_HOLD_SECONDS else est_hold
                    if est_periods > 1 then
                        record.power_w = 0
                        record_lib.save(rotor, record)
                        sim.property.set({ subject = rotor, values = { output_w = 0 } })
                    end
                    local applied = stages.add_energy(
                        exhaust_tile.matter,
                        -work.extracted_j,
                        { rotor = rotor, run = run, hold_s = hold_s }
                    )
                    local actual_j = if -applied > 0 then -applied else 0
                    if actual_j > 0 then
                        local raw_elapsed = sim.tick() - pass
                        local elapsed_ticks = if raw_elapsed > 0 then raw_elapsed else 0
                        local raw_act = elapsed_ticks // period_ticks + 1
                        local actual_periods = if raw_act > 1 then raw_act else 1
                        local elapsed_s = actual_periods * record_lib.PASS_SECONDS
                        power_w = actual_j / elapsed_s
                        local scaled_rpm = work.rpm * (actual_j / work.extracted_j) * (record_lib.PASS_SECONDS / elapsed_s)
                        rpm = if scaled_rpm < max_rpm then scaled_rpm else max_rpm
                    end
                end
            end
        end

        if not outlet.alive then
            return
        end
        record = record_lib.current(rotor, run)
        if record == nil or record.beat ~= pass then
            return
        end
        record.rpm = rpm
        record.power_w = power_w
        local refused = sim.property.set({
            subject = rotor,
            values = { output_w = power_w },
            hold_s = hold_s,
        })
        if refused ~= nil then
            record.power_w = 0
        end
        record_lib.save(rotor, record)
        local passes = record_lib.read_pass(rotor)
        passes.outlet = pass
        record_lib.save_pass(rotor, passes)
        record_lib.touch(rotor, run, OUTPUT_HOLD_SECONDS)
    end
end

-- Takes the rotor's watts off the grid and ends their lease.
function steam_turbine_turns.zero(rotor: Handle): ()
    sim.property.set({ subject = rotor, values = { output_w = 0 } })
end

function steam_turbine_turns.spawn(section: Handle, rotor: Handle, run: number, epoch: number): ()
    local kind = section.base or section.prototype
    sim.spawn_task(section, function()
        if kind == turbine.CORE then
            core_loop(rotor, run, epoch)
        elseif kind == turbine.INLET then
            inlet_loop(section, rotor, run, epoch)
        else
            exhaust_loop(section, rotor, run, epoch)
        end
    end)
end

return steam_turbine_turns
