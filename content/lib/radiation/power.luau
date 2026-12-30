-- Radiation power generation runtime: plasma-coupled `radiation_collector`
-- arrays and sealed polonium-210 `rtg` thermoelectric units.
--
-- Both generators drive `output_w` through leased `sim.property.set` writes
-- (`hold_s = 2.5 s`) refreshed on a `1.0 s` entity-scoped timer — never inside
-- `radiation.dose`, because `run_r4_receivers_pass` computes collector
-- `absorbed_j` after `radiation.dose` runs. Every electrical output obeys
-- conservation strictly (`radiation_collector`: 25% of absorbed radiant watts;
-- `rtg`: 10% of live isotope thermal decay watts).

local dock = require("@lib/dock")

local power = {}

type MessageArgs = { [string]: string | number | boolean | Quantity }

power.COLLECTOR_PROTOTYPE = "radiation_collector"
power.RTG_PROTOTYPE = "rtg"

power.COLLECTOR_TIMER = "lunatic/tfs:radiation_collector_tick"
power.RTG_TIMER = "lunatic/tfs:rtg_tick"

-- Refresh cadence (`1.0 s`) and P36 output lease window (`2.5 s`): more than
-- two timer intervals so healthy generators never lapse while halted scripts
-- fail closed to `0 W`.
power.TICK_SECONDS = 1.0
power.OUTPUT_HOLD_SECONDS = 2.5

-- Collector geometry (`content/structures/power/radiation_collector.luau`) and
-- honest electrical conversion efficiencies.
power.COLLECTOR_AREA_M2 = 1.0
power.COLLECTOR_EFFICIENCY = 0.25
power.RTG_EFFICIENCY = 0.10
power.RTG_ACTIVE_MIN_W = 1e-3

local DOCK_SEAT = "dock"
local PLASMA_MIN_MOL = 1e-6
local OUTPUT_EPSILON_W = 1e-12
local MIN_DT_SECONDS = 1e-6
local LN2 = math.log(2.0)

-- Exact per-mole thermal decay power (`ln(2) / half_life_s * energy_j_per_mol`)
-- matching every decaying isotope in `content/substances/radioactive/*.luau`:
--   * `polonium`:        30246.05 W/mol (Po-210; 0.1 mol -> 3024.6 W th, 302.5 W el)
--   * `radium`:             35.76 W/mol (Ra-226 secular-equilibrium chain)
--   * `radon`:         1131680.21 W/mol (Rn-222)
--   * `uranium`/`uf6`:      25.00 W/mol (tuned 362 yr U-238)
--   * `tritium`/`tritiated_water`: 1.955 W/mol (T2 / T2O, 2 decays/molecule)
local decay_watts_table: { [string]: number } = {
    polonium = (LN2 / 1.19556864e7) * 5.216962e11,
    radium = (LN2 / 5.049216e10) * 2.605104e12,
    radon = (LN2 / 3.303504e5) * 5.393530e11,
    uranium = (LN2 / 1.1422851e10) * 4.119924e11,
    uf6 = (LN2 / 1.1422851e10) * 4.119924e11,
    tritium = (LN2 / 3.887896e8) * 1.096459e9,
    tritiated_water = (LN2 / 3.887896e8) * 1.096459e9,
}
local DECAY_WATTS_PER_MOL: { [string]: number } = table.freeze(decay_watts_table)

local MSG_PREFIX = "lunatic/tfs:lib.radiation.power."
local MSG_COLLECTOR_ON = MSG_PREFIX .. "collector_on"
local MSG_COLLECTOR_ON_NO_PLASMA = MSG_PREFIX .. "collector_on_no_plasma"
local MSG_COLLECTOR_OFF = MSG_PREFIX .. "collector_off"
local MSG_COLLECTOR_EJECTED = MSG_PREFIX .. "collector_ejected"
local MSG_COLLECTOR_EMPTY = MSG_PREFIX .. "collector_empty"
local MSG_COLLECTOR_EXAMINE_OFF = MSG_PREFIX .. "collector_examine_off"
local MSG_COLLECTOR_EXAMINE_NO_VESSEL = MSG_PREFIX .. "collector_examine_no_vessel"
local MSG_COLLECTOR_EXAMINE_NO_PLASMA = MSG_PREFIX .. "collector_examine_no_plasma"
local MSG_COLLECTOR_EXAMINE_ACTIVE = MSG_PREFIX .. "collector_examine_active"
local MSG_RTG_EXAMINE_IDLE = MSG_PREFIX .. "rtg_examine_idle"
local MSG_RTG_EXAMINE_ACTIVE = MSG_PREFIX .. "rtg_examine_active"

local ZERO_PLACEHOLDER_MESSAGES: { string } = table.freeze({
    MSG_COLLECTOR_ON,
    MSG_COLLECTOR_ON_NO_PLASMA,
    MSG_COLLECTOR_OFF,
    MSG_COLLECTOR_EJECTED,
    MSG_COLLECTOR_EMPTY,
    MSG_COLLECTOR_EXAMINE_OFF,
    MSG_COLLECTOR_EXAMINE_NO_VESSEL,
    MSG_COLLECTOR_EXAMINE_NO_PLASMA,
    MSG_RTG_EXAMINE_IDLE,
})

local registered = false

local function send_msg(recipient: Handle, key: string, args: MessageArgs): ()
    sim.message.send({
        recipient = recipient,
        message = sim.msg(key, args),
    })
end

local function format_watts(watts: number): Quantity
    local safe = if watts == watts and watts > 0.0 then watts else 0.0
    return sim.qty(safe, "custom", {
        symbol = "W",
        scale = "micro_to_kilo",
        trim_decimals = 2,
    })
end

local function write_output(entity: Handle, watts: number): ()
    local safe = if watts == watts and watts > OUTPUT_EPSILON_W then watts else 0.0
    if safe > 0.0 then
        sim.property.set({
            subject = entity,
            values = { output_w = safe },
            hold_s = power.OUTPUT_HOLD_SECONDS,
        })
    else
        sim.property.set({
            subject = entity,
            values = { output_w = 0.0 },
        })
    end
end

local function docked_tank(collector: Handle): Handle?
    local seated = sim.seat.contents(collector, DOCK_SEAT)
    local tank = seated[1]
    if tank ~= nil and tank.alive then
        return tank
    end
    return nil
end

local function tank_plasma_moles(tank: Handle?): number
    if tank == nil or not tank.alive then
        return 0.0
    end
    local reading = sim.matter_read(tank)
    if reading == nil then
        return 0.0
    end
    local entry = reading.contents.plasma
    if entry == nil then
        return 0.0
    end
    local gas = entry.gas
    if gas == nil or gas ~= gas or gas <= 0.0 then
        return 0.0
    end
    return gas
end

-- Incident absorbed radiant power (W) on `collector`: takes the lesser of
-- `absorbed_j / radiation_seconds` (honoring per-source emission caps) and live
-- `sum(flux_k) * area_m2` (preventing inflation after long stepped passes).
local function collector_absorbed_watts(collector: Handle): number
    local reading = sim.radiation.read(collector)
    if reading == nil then
        return 0.0
    end
    local absorbed_j = reading.absorbed_j or 0.0
    if absorbed_j ~= absorbed_j or absorbed_j <= 0.0 then
        return 0.0
    end
    local dt_s = sim.radiation.get_settings().radiation_seconds
    local safe_dt = if dt_s == dt_s and dt_s > MIN_DT_SECONDS then dt_s else MIN_DT_SECONDS
    local from_absorbed_w = absorbed_j / safe_dt

    local flux_w = 0.0
    for _, kind_read in reading.by_kind do
        local flux = kind_read.flux_w_m2
        if flux == flux and flux > 0.0 then
            flux_w += flux * power.COLLECTOR_AREA_M2
        end
    end
    if flux_w <= 0.0 then
        return 0.0
    end
    return if from_absorbed_w < flux_w then from_absorbed_w else flux_w
end

local function collector_output_watts(
    collector: Handle,
    active_override: boolean?
): (number, number, boolean, boolean)
    local is_active = if active_override ~= nil
        then active_override
        else collector.state == "active"
    local tank = docked_tank(collector)
    local has_tank = tank ~= nil
    local has_plasma = tank_plasma_moles(tank) > PLASMA_MIN_MOL
    if not is_active or not has_plasma then
        return 0.0, 0.0, has_tank, has_plasma
    end
    local absorbed_w = collector_absorbed_watts(collector)
    if absorbed_w <= 0.0 then
        return 0.0, 0.0, has_tank, has_plasma
    end
    local raw_out = absorbed_w * power.COLLECTOR_EFFICIENCY
    local bounded = if raw_out < absorbed_w then raw_out else absorbed_w
    return bounded, absorbed_w, has_tank, has_plasma
end

local function schedule_collector_tick(collector: Handle): ()
    sim.timer.schedule({
        id = power.COLLECTOR_TIMER,
        scope = collector,
        delay_seconds = power.TICK_SECONDS,
        payload = nil,
    })
end

local function refresh_collector(collector: Handle, active_override: boolean?): ()
    if not collector.alive then
        return
    end
    local output_w = collector_output_watts(collector, active_override)
    write_output(collector, output_w)
end

-- Live thermal decay power (W) of all radioisotopes inside `rtg`.
local function rtg_thermal_watts(rtg: Handle): number
    local reading = sim.matter_read(rtg)
    if reading == nil then
        return 0.0
    end
    local total_w = 0.0
    for substance, entry in reading.contents do
        local w_per_mol = DECAY_WATTS_PER_MOL[substance]
        if w_per_mol ~= nil then
            local moles = (entry.solid or 0.0)
                + (entry.liquid or 0.0)
                + (entry.gas or 0.0)
                + (entry.suspended or 0.0)
            if moles == moles and moles > 0.0 then
                total_w += moles * w_per_mol
            end
        end
    end
    return total_w
end

local function rtg_output_watts(rtg: Handle): (number, number)
    local thermal_w = rtg_thermal_watts(rtg)
    if thermal_w ~= thermal_w or thermal_w <= 0.0 then
        return 0.0, 0.0
    end
    local raw_out = thermal_w * power.RTG_EFFICIENCY
    local bounded = if raw_out < thermal_w then raw_out else thermal_w
    if bounded <= power.RTG_ACTIVE_MIN_W then
        return 0.0, thermal_w
    end
    return bounded, thermal_w
end

local function schedule_rtg_tick(rtg: Handle): ()
    sim.timer.schedule({
        id = power.RTG_TIMER,
        scope = rtg,
        delay_seconds = power.TICK_SECONDS,
        payload = nil,
    })
end

local function refresh_rtg(rtg: Handle): ()
    if not rtg.alive then
        return
    end
    local output_w = rtg_output_watts(rtg)
    local next_state = if output_w > power.RTG_ACTIVE_MIN_W then "active" else "idle"
    if rtg.state ~= next_state then
        sim.appearance.set_state({ entity = rtg, state = next_state })
    end
    write_output(rtg, output_w)
end

local function on_collector_timer(ev: TimerFirePayload): ()
    local collector = ev.scope_entity
    if collector == nil or not collector.alive then
        return
    end
    if collector.state ~= "active" then
        write_output(collector, 0.0)
        return
    end
    refresh_collector(collector, true)
    schedule_collector_tick(collector)
end

local function on_rtg_timer(ev: TimerFirePayload): ()
    local rtg = ev.scope_entity
    if rtg == nil or not rtg.alive then
        return
    end
    refresh_rtg(rtg)
    schedule_rtg_tick(rtg)
end

local function on_collector_initialize(ev: EntityInitializeDonePayload): ()
    local collector = ev.entity
    if not collector.alive then
        return
    end
    refresh_collector(collector, nil)
    if collector.state == "active" then
        schedule_collector_tick(collector)
    end
end

local function on_rtg_initialize(ev: EntityInitializeDonePayload): ()
    local rtg = ev.entity
    if not rtg.alive then
        return
    end
    refresh_rtg(rtg)
    schedule_rtg_tick(rtg)
end

local function on_collector_transfer_done(ev: EntityTransferDonePayload): ()
    dock.answer(ev)
    if ev.result ~= "done" then
        return
    end
    local holder = ev.holder
    if holder ~= nil and holder.alive and ev.seat == DOCK_SEAT then
        refresh_collector(holder, nil)
    end
    local previous = ev.from_holder
    if previous ~= nil and previous.alive and ev.from_seat == DOCK_SEAT then
        refresh_collector(previous, nil)
    end
end

function power.on_collector_use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    local collector = ev.subject
    local user = ev.actor
    if ev.gesture == "alt_primary" then
        if dock.eject(collector, user) then
            sim.sound.play({ sound = "click", at = ev.at })
            write_output(collector, 0.0)
            send_msg(user, MSG_COLLECTOR_EJECTED, {})
        else
            send_msg(user, MSG_COLLECTOR_EMPTY, {})
        end
        return true
    end
    if ev.gesture ~= "primary" then
        return { replaced = false }
    end
    if ev.implement ~= nil then
        if dock.insert(ev) then
            return true
        end
        return { replaced = false }
    end

    sim.sound.play({ sound = "click", at = ev.at })
    if collector.state == "active" then
        sim.timer.cancel({ scope = collector, id = power.COLLECTOR_TIMER })
        sim.appearance.set_state({ entity = collector, state = "off" })
        write_output(collector, 0.0)
        send_msg(user, MSG_COLLECTOR_OFF, {})
    else
        sim.appearance.set_state({ entity = collector, state = "active" })
        refresh_collector(collector, true)
        schedule_collector_tick(collector)
        local has_plasma = tank_plasma_moles(docked_tank(collector)) > PLASMA_MIN_MOL
        send_msg(user, if has_plasma then MSG_COLLECTOR_ON else MSG_COLLECTOR_ON_NO_PLASMA, {})
    end
    return true
end

function power.on_collector_examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local collector = ev.subject
    if collector == nil or not collector.alive then
        return { lines = lines }
    end
    if collector.state ~= "active" then
        lines[#lines + 1] = {
            key = "radiation_collector_status",
            message = sim.msg(MSG_COLLECTOR_EXAMINE_OFF, {}),
        }
        return { lines = lines }
    end
    local output_w, absorbed_w, has_tank, has_plasma = collector_output_watts(collector, true)
    if not has_tank then
        lines[#lines + 1] = {
            key = "radiation_collector_status",
            message = sim.msg(MSG_COLLECTOR_EXAMINE_NO_VESSEL, {}),
        }
    elseif not has_plasma then
        lines[#lines + 1] = {
            key = "radiation_collector_status",
            message = sim.msg(MSG_COLLECTOR_EXAMINE_NO_PLASMA, {}),
        }
    else
        lines[#lines + 1] = {
            key = "radiation_collector_status",
            message = sim.msg(MSG_COLLECTOR_EXAMINE_ACTIVE, {
                output = format_watts(output_w),
                absorbed = format_watts(absorbed_w),
            }),
        }
    end
    return { lines = lines }
end

function power.on_rtg_examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local rtg = ev.subject
    if rtg == nil or not rtg.alive then
        return { lines = lines }
    end
    local output_w, thermal_w = rtg_output_watts(rtg)
    if output_w > power.RTG_ACTIVE_MIN_W then
        lines[#lines + 1] = {
            key = "rtg_status",
            message = sim.msg(MSG_RTG_EXAMINE_ACTIVE, {
                output = format_watts(output_w),
                thermal = format_watts(thermal_w),
            }),
        }
    else
        lines[#lines + 1] = {
            key = "rtg_status",
            message = sim.msg(MSG_RTG_EXAMINE_IDLE, {}),
        }
    end
    return { lines = lines }
end

-- Register messages, entity-scoped `1.0 s` timers, and both `radiation_collector`
-- and `rtg` behaviors (called from `content/main.luau`).
function power.register(): ()
    if registered then
        return
    end
    registered = true

    for _, key in ZERO_PLACEHOLDER_MESSAGES do
        sim.define("message", key, { placeholders = {} })
    end
    sim.define("message", MSG_COLLECTOR_EXAMINE_ACTIVE, {
        placeholders = { "output", "absorbed" },
    })
    sim.define("message", MSG_RTG_EXAMINE_ACTIVE, {
        placeholders = { "output", "thermal" },
    })

    local collector_timer = sim.define("timer", power.COLLECTOR_TIMER, { scope = "entity" })
    collector_timer:handle("timer.fire", { kind = "react" }, on_collector_timer)

    local rtg_timer = sim.define("timer", power.RTG_TIMER, { scope = "entity" })
    rtg_timer:handle("timer.fire", { kind = "react" }, on_rtg_timer)

    local collector_behavior = sim.define("behavior", "lunatic/tfs:" .. power.COLLECTOR_PROTOTYPE, {
        prototype = power.COLLECTOR_PROTOTYPE,
    })
    collector_behavior:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        power.on_collector_use
    )
    collector_behavior:handle(
        "entity.transfer.done",
        { kind = "react", issued_by_me = true },
        on_collector_transfer_done
    )
    collector_behavior:handle(
        "entity.initialize.done",
        { kind = "react" },
        on_collector_initialize
    )
    collector_behavior:handle("examine.lines", { kind = "transform" }, power.on_collector_examine)

    local rtg_behavior = sim.define("behavior", "lunatic/tfs:" .. power.RTG_PROTOTYPE, {
        prototype = power.RTG_PROTOTYPE,
    })
    rtg_behavior:handle("entity.initialize.done", { kind = "react" }, on_rtg_initialize)
    rtg_behavior:handle("examine.lines", { kind = "transform" }, power.on_rtg_examine)
end

return power
