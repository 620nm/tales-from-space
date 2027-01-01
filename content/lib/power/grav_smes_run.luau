-- The gravity battery's operating cycle and cryogenic loop: spin up, hold
-- the gravity field, spin down, south-panel status glyph, slow helium heating
-- and self-discharge, dynamic store capacity, relief venting, damage leaks,
-- temperature watches, engineering radio alarms, and quench seams.
local areas = require("@lib/areas")
local power_panel = require("@lib/power/power_panel")
local radio = require("@lib/radio")
local tuning = require("@lib/power/grav_battery_tuning")

local grav_smes_run = {}

export type Status = "charging" | "discharging" | "fault" | "unpowered" | "overtemp"

export type Report = {
    charging: string,
    fed: boolean,
    level: number,
    tripped: boolean,
}

export type MessageSpec = {
    read key: string,
    read placeholders: { string },
}

export type HeliumSnapshot = {
    has_helium: boolean,
    has_matter: boolean,
    helium_l: number,
    liquid_l: number,
    liquid_moles: number,
    gas_moles: number,
    total_moles: number,
    vessel_total_moles: number,
    vessel_gas_moles: number,
    temp_k: number,
    vessel_temp_k: number,
    pressure_kpa: number,
    heat_capacity_j_per_k: number,
    pressure_leaking: boolean,
    pressure_broken: boolean,
}

export type ThermalSnapshot = {
    has_helium: boolean,
    helium_l: number,
    liquid_l: number,
    temp_k: number,
    charge_j: number,
    capacity_limit_j: number,
    leak_rate_l_s: number,
    margin_ratio: number,
    time_to_quench_s: number?,
    alarm_band: number,
    excess: boolean,
}

local BODY = "grav_smes"
local STANDBY = "standby"
local STARTUP = "startup"
local ACTIVE = "active"
local SHUTDOWN = "shutdown"
local MESSAGE = "lunatic/tfs:lib.grav_smes_run."
local FIELD_PREFIX = "lunatic/tfs:grav_smes."

local WATCH_RISE = "grav_smes_rise"
local WATCH_COOL = "grav_smes_cool"
local RAMP_SECONDS = 0.8
local START_RESERVE_SECONDS = 10
local MAX_LAST_TOUCHED_BYTES = 128

type MatterPhase = "solid" | "liquid" | "gas" | "suspended"
local GAS_PHASES: { MatterPhase } = table.freeze({ "gas" :: MatterPhase })
local LEAK_PHASES: { MatterPhase } =
    table.freeze({ "gas" :: MatterPhase, "liquid" :: MatterPhase })

grav_smes_run.STATUSES = table.freeze({ "charging", "discharging", "fault", "unpowered", "overtemp" })
grav_smes_run.RAMP_TIMER = "lunatic/tfs:grav_smes_ramp"
grav_smes_run.SELF_DRAW_W = tuning.SELF_DRAW_W

grav_smes_run.FIELDS = table.freeze({
    HELIUM_L = FIELD_PREFIX .. "helium_l",
    HELIUM_TEMP_K = FIELD_PREFIX .. "helium_temp_k",
    CAPACITY_LIMIT_J = FIELD_PREFIX .. "capacity_limit_j",
    TIME_TO_QUENCH_S = FIELD_PREFIX .. "time_to_quench_s",
    LEAK_RATE_L_S = FIELD_PREFIX .. "leak_rate_l_s",
    DAMAGE_LEAK_L_S = FIELD_PREFIX .. "damage_leak_l_s",
    MARGIN_RATIO = FIELD_PREFIX .. "margin_ratio",
    LAST_TOUCHED_BY = FIELD_PREFIX .. "last_touched_by",
    ALARM_BAND = FIELD_PREFIX .. "alarm_band",
    ALARM_NEXT_TICK = FIELD_PREFIX .. "alarm_next_tick",
    WATCH_STATE = FIELD_PREFIX .. "watch_state",
    LOOP_GEN = FIELD_PREFIX .. "loop_gen",
    QUENCH_FAULT = FIELD_PREFIX .. "quench_fault",
})

local FIELDS = grav_smes_run.FIELDS

local EMPTY_PLACEHOLDERS: { string } = table.freeze({} :: { string })
local ALARM_PLACEHOLDERS: { string } = table.freeze({ "temp", "limit", "margin" })
local ALARM_IN_AREA_PLACEHOLDERS: { string } =
    table.freeze({ "temp", "limit", "margin", "area" })
local LEAK_PLACEHOLDERS: { string } = table.freeze({ "rate" })
local LEAK_IN_AREA_PLACEHOLDERS: { string } = table.freeze({ "rate", "area" })

local MESSAGE_SPECS: { MessageSpec } = table.freeze({
    table.freeze({ key = MESSAGE .. "not_standby", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "no_charge", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "starting", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "not_running", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "stopping", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "vessel_leak", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "alarm_caution", placeholders = ALARM_PLACEHOLDERS }),
    table.freeze({
        key = MESSAGE .. "alarm_caution_in_area",
        placeholders = ALARM_IN_AREA_PLACEHOLDERS,
    }),
    table.freeze({ key = MESSAGE .. "alarm_warning", placeholders = ALARM_PLACEHOLDERS }),
    table.freeze({
        key = MESSAGE .. "alarm_warning_in_area",
        placeholders = ALARM_IN_AREA_PLACEHOLDERS,
    }),
    table.freeze({ key = MESSAGE .. "alarm_critical", placeholders = ALARM_PLACEHOLDERS }),
    table.freeze({
        key = MESSAGE .. "alarm_critical_in_area",
        placeholders = ALARM_IN_AREA_PLACEHOLDERS,
    }),
    table.freeze({ key = MESSAGE .. "alarm_leak", placeholders = LEAK_PLACEHOLDERS }),
    table.freeze({
        key = MESSAGE .. "alarm_leak_in_area",
        placeholders = LEAK_IN_AREA_PLACEHOLDERS,
    }),
})

-- Every message key and placeholder list spoken by this module, for roster registration.
function grav_smes_run.message_specs(): { MessageSpec }
    return MESSAGE_SPECS
end

-- Plain key list retained for callers that only enumerate message ids.
function grav_smes_run.message_keys(): { string }
    local keys: { string } = {}
    for _, spec in MESSAGE_SPECS do
        keys[#keys + 1] = spec.key
    end
    return keys
end

-- Define every server-replicated entity field owned by the gravity battery.
function grav_smes_run.define_fields(): ()
    for _, key in {
        FIELDS.HELIUM_L,
        FIELDS.HELIUM_TEMP_K,
        FIELDS.CAPACITY_LIMIT_J,
        FIELDS.TIME_TO_QUENCH_S,
        FIELDS.LEAK_RATE_L_S,
        FIELDS.DAMAGE_LEAK_L_S,
        FIELDS.MARGIN_RATIO,
    } do
        sim.define("entity_field", key, { schema = "float", replicate = "server" })
    end
    for _, key in { FIELDS.ALARM_BAND, FIELDS.ALARM_NEXT_TICK, FIELDS.LOOP_GEN } do
        sim.define("entity_field", key, { schema = "int", replicate = "server" })
    end
    sim.define("entity_field", FIELDS.QUENCH_FAULT, { schema = "bool", replicate = "server" })
    sim.define("entity_field", FIELDS.LAST_TOUCHED_BY, {
        schema = { kind = "str", max_bytes = MAX_LAST_TOUCHED_BYTES },
        replicate = "server",
    })
    sim.define("entity_field", FIELDS.WATCH_STATE, {
        schema = { kind = "str", max_bytes = 64 },
        replicate = "server",
    })
end

local function tell(actor: Handle?, key: string): ()
    if actor ~= nil then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    end
end

local function read_float(body: Handle, key: string): number
    local raw = sim.field.get(body, key)
    return if type(raw) == "number" then raw else 0.0
end

local function read_int(body: Handle, key: string): number
    local raw = sim.field.get(body, key)
    return if type(raw) == "number" then raw // 1 else 0
end

local function set_float_if_changed(body: Handle, key: string, value: number, eps: number): boolean
    local prev = sim.field.get(body, key)
    if type(prev) == "number" and math.abs(prev - value) < eps then
        return false
    end
    sim.field.set({ entity = body, key = key, value = value })
    return true
end

local function round_to(value: number, scale: number): number
    return ((value * scale + 0.5) // 1) / scale
end

local function truncate_utf8(text: string, max_bytes: number): string
    if #text <= max_bytes then
        return text
    end
    local cut = max_bytes
    while cut > 0 do
        local byte = string.byte(text, cut + 1)
        if byte == nil or byte < 128 or byte >= 192 then
            break
        end
        cut -= 1
    end
    return string.sub(text, 1, cut)
end

local function base_of(state: string?): string?
    return if state ~= nil then string.match(state, "^[^_]+") else nil
end

local function is_piped_stage(state: string?): boolean
    return state ~= nil and state ~= "welded" and state ~= "clamped" and state ~= "wired"
end

local function set_state(body: Handle, state: string, current_state: string?): ()
    if (current_state or body.state) ~= state then
        sim.appearance.set_state({ entity = body, state = state })
    end
end

-- Resolve `vent_cell` from the rotated footprint (0-based index 1 -> Lua slot 2).
function grav_smes_run.vent_tile(body: Handle): TileAddress?
    local cells = body.footprint
    if cells ~= nil then
        local cell = cells[tuning.VESSEL_VENT_CELL + 1]
        if cell ~= nil then
            return cell
        end
    end
    return body.tile
end

-- Read the cryostat vessel's helium and total-material inventories, liquid
-- volume, temperature, pressure, heat capacity, and pressure-failure flags.
function grav_smes_run.read_helium(body: Handle): HeliumSnapshot
    local read = sim.matter_read(body)
    if read == nil then
        return {
            has_helium = false,
            has_matter = false,
            helium_l = 0.0,
            liquid_l = 0.0,
            liquid_moles = 0.0,
            gas_moles = 0.0,
            total_moles = 0.0,
            vessel_total_moles = 0.0,
            vessel_gas_moles = 0.0,
            temp_k = 0.0,
            vessel_temp_k = 0.0,
            pressure_kpa = 0.0,
            heat_capacity_j_per_k = 0.0,
            pressure_leaking = false,
            pressure_broken = false,
        }
    end
    local vessel_total_moles = 0.0
    local vessel_gas_moles = 0.0
    for _, phases in read.contents do
        local gas = if phases.gas ~= nil then phases.gas else 0.0
        local liq = if phases.liquid ~= nil then phases.liquid else 0.0
        local sol = if phases.solid ~= nil then phases.solid else 0.0
        local susp = if phases.suspended ~= nil then phases.suspended else 0.0
        vessel_gas_moles += gas
        vessel_total_moles += gas + liq + sol + susp
    end
    local has_matter = vessel_total_moles > 1e-6
    local he = read.contents[tuning.HELIUM_SUBSTANCE]
    local liquid_moles = if he ~= nil and he.liquid ~= nil then he.liquid else 0.0
    local gas_moles = if he ~= nil and he.gas ~= nil then he.gas else 0.0
    local solid_moles = if he ~= nil and he.solid ~= nil then he.solid else 0.0
    local total_moles = liquid_moles + gas_moles + solid_moles
    local liquid_l = if he ~= nil and he.liquid_ml ~= nil
        then he.liquid_ml / 1000.0
        else liquid_moles / tuning.HELIUM_MOL_PER_L
    local has_helium = total_moles >= tuning.HELIUM_MIN_MOLES
    local integrity = read.integrity
    return {
        has_helium = has_helium,
        has_matter = has_matter,
        helium_l = total_moles / tuning.HELIUM_MOL_PER_L,
        liquid_l = liquid_l,
        liquid_moles = liquid_moles,
        gas_moles = gas_moles,
        total_moles = total_moles,
        vessel_total_moles = vessel_total_moles,
        vessel_gas_moles = vessel_gas_moles,
        temp_k = if has_helium then read.temp_k else 0.0,
        vessel_temp_k = if has_matter then read.temp_k else 0.0,
        pressure_kpa = read.pressure_kpa,
        heat_capacity_j_per_k = read.heat_capacity_j_per_k,
        pressure_leaking = integrity ~= nil and integrity.leaking == true,
        pressure_broken = integrity ~= nil and integrity.broken == true,
    }
end

-- Resolve a human-readable attribution label for `actor`.
function grav_smes_run.actor_attribution(actor: Handle?): string?
    if actor == nil or not actor.alive then
        return nil
    end
    local mind = actor.mind
    if mind ~= nil and mind.name ~= "" then
        return mind.name
    end
    local name = actor.name
    return if name ~= nil and name ~= "" then name else nil
end

-- Record who last configured or operated `body` for quench ledger attribution.
function grav_smes_run.record_touch(body: Handle, actor: Handle?): ()
    if not body.alive then
        return
    end
    local who = grav_smes_run.actor_attribution(actor)
    if who == nil then
        return
    end
    local clipped = truncate_utf8(who, MAX_LAST_TOUCHED_BYTES)
    if clipped ~= "" and sim.field.get(body, FIELDS.LAST_TOUCHED_BY) ~= clipped then
        sim.field.set({ entity = body, key = FIELDS.LAST_TOUCHED_BY, value = clipped })
    end
end

-- Last recorded operator name on `body`, or nil if untouched.
function grav_smes_run.last_touched_by(body: Handle): string?
    local raw = sim.field.get(body, FIELDS.LAST_TOUCHED_BY)
    return if type(raw) == "string" and raw ~= "" then raw else nil
end

-- Deduct up to `joules` from `body`'s store via `store.charge_j` (self-discharge
-- and quench energy dump). Returns actual joules deducted.
function grav_smes_run.drain_charge(body: Handle, joules: number): number
    if joules <= 0.0 or not body.alive then
        return 0.0
    end
    local store = sim.flow.store(body)
    if store == nil or store.unlimited or store.charge_j <= 0.0 then
        return 0.0
    end
    local take = if store.charge_j > joules then joules else store.charge_j
    if sim.property.set({ subject = body, values = { ["store.charge_j"] = store.charge_j - take } }) ~= nil then
        return 0.0
    end
    return take
end

local function effective_leak_rate(body: Handle, he: HeliumSnapshot): number
    local rate = read_float(body, FIELDS.DAMAGE_LEAK_L_S)
    return if he.pressure_leaking and rate < tuning.PRESSURE_LEAK_RATE_L_S
        then tuning.PRESSURE_LEAK_RATE_L_S
        else rate
end

local function status_of(report: Report, running: boolean, fault: boolean, overtemp: boolean): Status
    if report.tripped or fault then
        return "fault"
    elseif overtemp then
        return "overtemp"
    elseif report.charging == "charging" then
        return "charging"
    elseif running then
        return if report.level > 0 then "discharging" else "unpowered"
    elseif report.fed then
        return "charging"
    end
    return "unpowered"
end

local function dressed(
    body: Handle,
    base: string,
    report: Report?,
    fault_override: boolean?
): string?
    local fault = if fault_override ~= nil
        then fault_override
        else sim.field.get(body, FIELDS.QUENCH_FAULT) == true
    if fault then
        return base .. "_quench"
    end
    local seen: Report
    if report ~= nil then
        seen = report
    else
        local store = sim.flow.store(body)
        if store == nil then
            return nil
        end
        seen = { charging = store.charging, fed = store.fed, level = store.level, tripped = false }
    end
    local overtemp = read_int(body, FIELDS.ALARM_BAND) >= tuning.OVERTEMP_BAND
    return base .. "_" .. status_of(seen, base == ACTIVE, false, overtemp)
end

local function settled(body: Handle, base: string): string
    return dressed(body, base, nil, nil) or base
end
grav_smes_run.settled = settled

local function show_status(body: Handle, report: Report?, fault_override: boolean?): ()
    local cur = body.state
    local base = base_of(cur)
    if base ~= STANDBY and base ~= ACTIVE then
        return
    end
    local state = dressed(body, if base == ACTIVE then ACTIVE else STANDBY, report, fault_override)
    if state ~= nil then
        set_state(body, state, cur)
    end
end
grav_smes_run.show_status = show_status

-- Assert or clear the quench fault overlay during quench warning.
function grav_smes_run.set_fault_dress(body: Handle, on: boolean): ()
    if body.alive then
        sim.field.set({ entity = body, key = FIELDS.QUENCH_FAULT, value = on })
        show_status(body, nil, on)
    end
end

local function spin_down(body: Handle): ()
    if
        sim.property.set({
            subject = body,
            values = { internal_load = false, ["gravity_source.on"] = false },
        }) ~= nil
    then
        return
    end
    set_state(body, SHUTDOWN)
    sim.timer.schedule({ id = grav_smes_run.RAMP_TIMER, scope = body, delay_seconds = RAMP_SECONDS })
end

-- Drop the gravity field immediately when a quench commits.
function grav_smes_run.force_field_stop(body: Handle): ()
    if not body.alive then
        return
    end
    sim.timer.cancel({ scope = body, id = grav_smes_run.RAMP_TIMER })
    sim.property.set({
        subject = body,
        values = { internal_load = false, ["gravity_source.on"] = false },
    })
    local cur = body.state
    local base = base_of(cur)
    if base == ACTIVE or base == STARTUP or base == SHUTDOWN then
        set_state(body, settled(body, STANDBY), cur)
    end
end

function grav_smes_run.start(body: Handle, actor: Handle?): ()
    grav_smes_run.record_touch(body, actor)
    if base_of(body.state) ~= STANDBY or sim.field.get(body, FIELDS.QUENCH_FAULT) == true then
        tell(actor, MESSAGE .. "not_standby")
        return
    end
    local store = sim.flow.store(body)
    if store == nil or store.charge_j < grav_smes_run.SELF_DRAW_W * START_RESERVE_SECONDS then
        tell(actor, MESSAGE .. "no_charge")
        return
    end
    tell(actor, MESSAGE .. "starting")
    if
        sim.property.set({
            subject = body,
            values = { internal_load = true, ["gravity_source.on"] = true },
        }) ~= nil
    then
        return
    end
    set_state(body, STARTUP)
    sim.timer.schedule({ id = grav_smes_run.RAMP_TIMER, scope = body, delay_seconds = RAMP_SECONDS })
end

function grav_smes_run.on_timer_fire(ev: TimerFirePayload): ()
    if ev.timer ~= grav_smes_run.RAMP_TIMER then
        return
    end
    local body = ev.scope_entity
    if body == nil or not body.alive then
        return
    end
    local cur = body.state
    if cur == SHUTDOWN then
        set_state(body, settled(body, STANDBY), cur)
    elseif cur == STARTUP then
        set_state(body, settled(body, ACTIVE), cur)
    end
end

function grav_smes_run.stop(body: Handle, actor: Handle?): ()
    grav_smes_run.record_touch(body, actor)
    local base = base_of(body.state)
    if base ~= ACTIVE and base ~= STARTUP then
        tell(actor, MESSAGE .. "not_running")
        return
    end
    tell(actor, MESSAGE .. "stopping")
    spin_down(body)
end

-- `interaction.act`: the panel's start and stop buttons.
function grav_smes_run.act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.action == "start" then
        grav_smes_run.start(ev.subject, ev.actor)
        return true
    elseif ev.action == "stop" then
        grav_smes_run.stop(ev.subject, ev.actor)
        return true
    end
    return { replaced = false }
end

-- Build the `cryo` view block for `power_panel.luau` / `ui/documents/power.ts`.
function grav_smes_run.panel_view(body: Handle): { [string]: any }
    local store = sim.flow.store(body)
    local he = grav_smes_run.read_helium(body)
    local piped = is_piped_stage(body.state)
    local has_he = piped and he.has_helium
    local charge_j = if store ~= nil then store.charge_j else 0.0
    local cap_j = if store ~= nil then store.capacity_j else tuning.capacity_j(he.temp_k, has_he)
    local leak_l_s = effective_leak_rate(body, he)
    local margin = tuning.margin_ratio(charge_j, he.temp_k, has_he)
    local ttq = tuning.estimate_time_to_quench_s(
        charge_j,
        he.temp_k,
        he.helium_l,
        he.heat_capacity_j_per_k,
        leak_l_s,
        has_he
    )
    return {
        cryo = {
            helium_l = round_to(he.helium_l, 10.0),
            helium_capacity_l = tuning.HELIUM_CAPACITY_L,
            has_helium = has_he,
            temp_k = if has_he then round_to(he.temp_k, 100.0) else nil,
            boil_k = tuning.HELIUM_BOIL_K,
            tc_k = tuning.HELIUM_TC_K,
            capacity_limit_j = cap_j,
            max_capacity_j = tuning.MAX_CAPACITY_J,
            leak_rate_l_s = round_to(leak_l_s, 100.0),
            time_to_quench_s = if ttq ~= nil then (ttq + 0.5) // 1 else nil,
            margin_ratio = round_to(margin, 1000.0),
            alarm_band = read_int(body, FIELDS.ALARM_BAND),
            excess = charge_j > cap_j,
        },
    }
end

local function on_panel_touch(ev: any): ()
    grav_smes_run.record_touch(ev.subject, ev.actor)
end

local PANEL_CONFIG: power_panel.Config = {
    throttles = true,
    gravity_controls = true,
    empty_hand_only = true,
    on_act = grav_smes_run.act,
    extra_view = grav_smes_run.panel_view,
    on_touch = on_panel_touch,
}

function grav_smes_run.panel_config(): power_panel.Config
    return PANEL_CONFIG
end

-- Arm directional vessel temperature watches for boil, quench, Tc,
-- and re-cooling crossings without redundant re-arming when targets hold.
local function arm_temperature_watches(body: Handle, he: HeliumSnapshot, charge_j: number): ()
    if not he.has_helium then
        if sim.field.has(body, FIELDS.WATCH_STATE) then
            sim.field.clear({ entity = body, key = FIELDS.WATCH_STATE })
        end
        return
    end
    local rise_k, cool_k = tuning.watch_targets(he.temp_k, charge_j)
    local sig = (if rise_k ~= nil then tostring(round_to(rise_k, 100)) else "-")
        .. "|"
        .. (if cool_k ~= nil then tostring(round_to(cool_k, 100)) else "-")
    if sim.field.get(body, FIELDS.WATCH_STATE) == sig then
        return
    end
    sim.field.set({ entity = body, key = FIELDS.WATCH_STATE, value = sig })
    if rise_k ~= nil then
        sim.vessel.watch_temperature({
            entity = body,
            target_k = rise_k,
            direction = "above",
            request_id = WATCH_RISE,
        })
    end
    if cool_k ~= nil then
        sim.vessel.watch_temperature({
            entity = body,
            target_k = cool_k,
            direction = "below",
            request_id = WATCH_COOL,
        })
    end
end

-- Broadcast throttled, escalating alarms on the engineering radio channel.
local function maybe_broadcast_alarm(
    body: Handle,
    he: HeliumSnapshot,
    cap_j: number,
    margin: number,
    leak_rate_l_s: number,
    exceeded: boolean
): number
    local alarm = tuning.alarm_for_margin(margin, exceeded)
    local prev_band = read_int(body, FIELDS.ALARM_BAND)
    if alarm == nil then
        if prev_band ~= 0 then
            sim.field.set({ entity = body, key = FIELDS.ALARM_BAND, value = 0 })
            sim.field.set({ entity = body, key = FIELDS.ALARM_NEXT_TICK, value = 0 })
        end
        return 0
    end
    local active_risk = exceeded
        or leak_rate_l_s > 0.0
        or not he.has_helium
        or he.temp_k > tuning.HELIUM_REF_K + tuning.ALARM_TEMP_MARGIN_K
    if not active_risk then
        return prev_band
    end
    local now = sim.tick()
    if alarm.band > prev_band or now >= read_int(body, FIELDS.ALARM_NEXT_TICK) then
        sim.field.set({ entity = body, key = FIELDS.ALARM_BAND, value = alarm.band })
        sim.field.set({
            entity = body,
            key = FIELDS.ALARM_NEXT_TICK,
            value = now + sim.ticks(alarm.cooldown_s),
        })
        local temp = sim.qty(he.temp_k, "k", { decimals = 2 })
        local limit = sim.qty(cap_j / 1_000_000.0, "custom", { symbol = "MJ", decimals = 1 })
        local margin_qty =
            sim.qty((margin * 100.0 + 0.5) // 1, "percent", { precision = "integer" })
        local room = areas.name(body)
        local text = if room ~= nil
            then sim.msg(alarm.key .. "_in_area", {
                temp = temp,
                limit = limit,
                margin = margin_qty,
                area = room,
            })
            else sim.msg(alarm.key, {
                temp = temp,
                limit = limit,
                margin = margin_qty,
            })
        sim.radio.say({
            speaker = body,
            channel = radio.channels.engineering,
            text = text,
        })
        local at = body.tile
        if at ~= nil then
            sim.sound.play({ sound = tuning.ALARM_SOUND, at = at })
        end
    end
    return alarm.band
end

local function persist_telemetry(
    body: Handle,
    he: HeliumSnapshot,
    cap_j: number,
    leak_l_s: number,
    margin: number,
    ttq: number?
): boolean
    local changed = set_float_if_changed(body, FIELDS.HELIUM_L, round_to(he.helium_l, 10.0), 0.05)
    local temp_val = if he.has_helium then round_to(he.temp_k, 100.0) else 0.0
    changed = set_float_if_changed(body, FIELDS.HELIUM_TEMP_K, temp_val, 0.005) or changed
    changed = set_float_if_changed(body, FIELDS.CAPACITY_LIMIT_J, cap_j, 500.0) or changed
    changed = set_float_if_changed(body, FIELDS.LEAK_RATE_L_S, round_to(leak_l_s, 100.0), 0.01) or changed
    changed = set_float_if_changed(body, FIELDS.MARGIN_RATIO, round_to(margin, 1000.0), 0.001) or changed
    if ttq ~= nil then
        changed = set_float_if_changed(body, FIELDS.TIME_TO_QUENCH_S, (ttq + 0.5) // 1, 0.5) or changed
    elseif sim.field.has(body, FIELDS.TIME_TO_QUENCH_S) then
        sim.field.clear({ entity = body, key = FIELDS.TIME_TO_QUENCH_S })
        changed = true
    end
    return changed
end

local function vent_vessel_out(
    body: Handle,
    vent: TileAddress?,
    amount: number,
    phases: { MatterPhase }
): ()
    if amount <= 0.0 then
        return
    end
    if vent ~= nil and sim.matter_read(vent.matter) ~= nil then
        sim.matter.transfer({
            from = body,
            to = vent.matter,
            amount = amount,
            phases = phases,
        })
    else
        sim.matter.extract({
            owner = body,
            amount = amount,
            phases = phases,
        })
    end
end

-- Apply one 2-second heating, self-discharge, damage-leak, and relief pass.
-- Returns the post-discharge charge without writing `store.charge_j` so
-- `sync_thermal_state` can order charge and capacity writes monotonically.
local function apply_thermal_step(
    body: Handle,
    store: FlowStore,
    he: HeliumSnapshot
): (number, boolean)
    local charge_j = store.charge_j
    local charge_changed = false
    local heat_j = tuning.heat_w(charge_j) * tuning.HEATING_INTERVAL_SECONDS
    if not store.unlimited and charge_j > 0.0 then
        local next_charge = if charge_j > heat_j then charge_j - heat_j else 0.0
        if next_charge ~= charge_j then
            charge_j = next_charge
            charge_changed = true
        end
    end
    if not he.has_matter then
        return charge_j, charge_changed
    end
    local damage_leak = read_float(body, FIELDS.DAMAGE_LEAK_L_S)
    local breach_leak = effective_leak_rate(body, he)
    local breach_heat_j = if breach_leak > 0.0 and he.vessel_temp_k < tuning.AMBIENT_TEMP_K
        then breach_leak * tuning.LEAK_AMBIENT_HEAT_W_PER_L_S * tuning.HEATING_INTERVAL_SECONDS
        else 0.0
    sim.matter.add_energy({ owner = body, joules = heat_j + breach_heat_j })
    local vent = grav_smes_run.vent_tile(body)
    if damage_leak > 0.0 then
        local leak_mol = damage_leak * tuning.HELIUM_MOL_PER_L * tuning.HEATING_INTERVAL_SECONDS
        if leak_mol > he.vessel_total_moles then
            leak_mol = he.vessel_total_moles
        end
        vent_vessel_out(body, vent, leak_mol, LEAK_PHASES)
    end
    local vent_mol =
        tuning.relief_vent_moles(he.temp_k, he.pressure_kpa, he.vessel_gas_moles, he.gas_moles)
    vent_vessel_out(body, vent, vent_mol, GAS_PHASES)
    return charge_j, charge_changed
end

local function sync_thermal_state(body: Handle, apply_step: boolean): ThermalSnapshot?
    if not body.alive then
        return nil
    end
    local store = sim.flow.store(body)
    if store == nil then
        return nil
    end
    local piped = is_piped_stage(body.state)
    local he = grav_smes_run.read_helium(body)
    local has_he = piped and he.has_helium
    local charge_j = store.charge_j
    local charge_changed = false
    if apply_step and piped then
        charge_j, charge_changed = apply_thermal_step(body, store, he)
    end
    local target_cap = tuning.capacity_j(he.temp_k, has_he)
    local sync_cap = tuning.should_sync_capacity(store.capacity_j, target_cap, charge_j)
    if not sync_cap then
        target_cap = store.capacity_j
    end
    local leak_l_s = if piped then effective_leak_rate(body, he) else 0.0

    local exceeded = charge_j > target_cap
    local margin = tuning.margin_ratio(charge_j, he.temp_k, has_he)
    local ttq = tuning.estimate_time_to_quench_s(
        charge_j,
        he.temp_k,
        he.helium_l,
        he.heat_capacity_j_per_k,
        leak_l_s,
        has_he
    )
    local prev_band = read_int(body, FIELDS.ALARM_BAND)
    local band = if piped
        then maybe_broadcast_alarm(body, he, target_cap, margin, leak_l_s, exceeded)
        else 0
    if piped then
        arm_temperature_watches(body, he, charge_j)
    end
    local changed = persist_telemetry(body, he, target_cap, leak_l_s, margin, ttq)
    if (band >= tuning.OVERTEMP_BAND) ~= (prev_band >= tuning.OVERTEMP_BAND) then
        if not exceeded and sim.field.get(body, FIELDS.QUENCH_FAULT) ~= true then
            show_status(body, nil)
        end
        changed = true
    end
    -- Write store properties after telemetry/dress updates in monotonic order
    -- (since self-discharge only reduces `charge_j`) so `flow.store_excess.done`
    -- never flaps transiently across a single thermal step.
    if exceeded then
        if sync_cap then
            sim.property.set({ subject = body, values = { ["store.capacity_j"] = target_cap } })
        end
        if charge_changed then
            sim.property.set({ subject = body, values = { ["store.charge_j"] = charge_j } })
        end
    else
        if charge_changed then
            sim.property.set({ subject = body, values = { ["store.charge_j"] = charge_j } })
        end
        if sync_cap then
            sim.property.set({ subject = body, values = { ["store.capacity_j"] = target_cap } })
        end
    end
    if changed then
        power_panel.refresh(body, PANEL_CONFIG)
    end
    return {
        has_helium = has_he,
        helium_l = he.helium_l,
        liquid_l = he.liquid_l,
        temp_k = he.temp_k,
        charge_j = charge_j,
        capacity_limit_j = target_cap,
        leak_rate_l_s = leak_l_s,
        margin_ratio = margin,
        time_to_quench_s = ttq,
        alarm_band = band,
        excess = exceeded,
    }
end

-- Re-sync thermal telemetry and capacity limits for quench or external callers.
function grav_smes_run.sync_thermal(body: Handle): ThermalSnapshot?
    return sync_thermal_state(body, false)
end

local function ensure_thermal_loop(body: Handle): ()
    if not body.alive or not is_piped_stage(body.state) then
        return
    end
    local gen = read_int(body, FIELDS.LOOP_GEN) + 1
    sim.field.set({ entity = body, key = FIELDS.LOOP_GEN, value = gen })
    sim.spawn_task(body, function()
        while body.alive and read_int(body, FIELDS.LOOP_GEN) == gen do
            sim.sleep(tuning.HEATING_INTERVAL_SECONDS)
            if not body.alive or read_int(body, FIELDS.LOOP_GEN) ~= gen then
                return
            end
            if not is_piped_stage(body.state) then
                return
            end
            sync_thermal_state(body, true)
        end
    end)
end

-- Set or raise the vessel's damage-induced helium leak rate (L/s).
function grav_smes_run.set_leak_rate(body: Handle, rate_l_s: number, actor: Handle?): ()
    if not body.alive then
        return
    end
    local clamped = if rate_l_s < 0.0
        then 0.0
        elseif rate_l_s > tuning.LEAK_MAX_RATE_L_S then tuning.LEAK_MAX_RATE_L_S
        else rate_l_s
    local prev = read_float(body, FIELDS.DAMAGE_LEAK_L_S)
    if clamped == prev then
        return
    end
    sim.field.set({ entity = body, key = FIELDS.DAMAGE_LEAK_L_S, value = clamped })
    if actor ~= nil then
        grav_smes_run.record_touch(body, actor)
    end
    if clamped > prev and clamped > 0.0 then
        local vent = grav_smes_run.vent_tile(body)
        if vent ~= nil then
            sim.sound.play({ sound = tuning.LEAK_SOUND, at = vent })
        end
        local rate_qty = sim.qty(clamped, "custom", { symbol = "L/s", decimals = 1 })
        local room = areas.name(body)
        local text = if room ~= nil
            then sim.msg(MESSAGE .. "alarm_leak_in_area", {
                rate = rate_qty,
                area = room,
            })
            else sim.msg(MESSAGE .. "alarm_leak", {
                rate = rate_qty,
            })
        sim.radio.say({
            speaker = body,
            channel = radio.channels.engineering,
            text = text,
        })
    end
    sync_thermal_state(body, false)
end

-- Additive leak damage seam for blasts and chain quenches.
function grav_smes_run.add_leak_damage(body: Handle, delta_l_s: number, actor: Handle?): ()
    if delta_l_s > 0.0 and body.alive then
        grav_smes_run.set_leak_rate(body, read_float(body, FIELDS.DAMAGE_LEAK_L_S) + delta_l_s, actor)
    end
end

-- `structure.changed`: manage coolant manifold plumbing on pipe steps and
-- dress a newly glazed machine in its status glyph.
function grav_smes_run.on_changed(ev: StructureChangedPayload): ()
    local body = ev.structure
    if ev.previous == "piped" and ev.state == "wired" then
        -- Unbolting the 9 coolant pipes vents any material held in the vessel.
        local he = grav_smes_run.read_helium(body)
        local vent = grav_smes_run.vent_tile(body)
        vent_vessel_out(body, vent, he.vessel_total_moles, LEAK_PHASES)
        sync_thermal_state(body, false)
        return
    end
    if ev.previous == "wired" and ev.state == "piped" then
        sync_thermal_state(body, false)
        ensure_thermal_loop(body)
        return
    end
    if ev.previous == "cased" and ev.state == STANDBY then
        show_status(body, nil)
        sync_thermal_state(body, false)
        ensure_thermal_loop(body)
    end
end

-- `flow.store.done`: the glyph follows the store.
function grav_smes_run.on_store(ev: FlowStoreDonePayload): ()
    show_status(ev.subject, {
        charging = ev.charging,
        fed = ev.fed,
        level = ev.level,
        tripped = ev.tripped,
    })
end

-- `flow.load.done`: a load the store cannot pay stops the field.
function grav_smes_run.on_load(ev: FlowLoadDonePayload): ()
    if ev.supplied then
        return
    end
    local subject = ev.subject
    local base = base_of(subject.state)
    if base == ACTIVE or base == STARTUP then
        spin_down(subject)
    end
end

-- `vessel.temperature_watch.done`: crisp reaction when helium crosses boil,
-- quench temperature, Tc, or cools back below boiling.
function grav_smes_run.on_temperature_watch(ev: VesselTemperatureWatchDonePayload): ()
    if ev.result ~= "done" or not ev.success then
        return
    end
    local body = ev.entity
    if not body.alive or body.prototype ~= BODY then
        return
    end
    sim.field.clear({ entity = body, key = FIELDS.WATCH_STATE })
    sync_thermal_state(body, false)
end

-- `structural.threshold.done`: structural impact opens a helium leak stage.
function grav_smes_run.on_structural_threshold(ev: StructuralThresholdDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    local body = ev.target
    if body == nil or not body.alive or body.prototype ~= BODY then
        return
    end
    local rate = tuning.leak_rate_for_threshold(ev.threshold)
    if rate ~= nil and rate > read_float(body, FIELDS.DAMAGE_LEAK_L_S) then
        grav_smes_run.set_leak_rate(body, rate, nil)
    end
end

-- `flow.store_excess.done`: sync overtemp alarm/panel immediately on excess
-- crossings; the quench sequence attaches beside this handler.
function grav_smes_run.on_store_excess(ev: FlowStoreExcessDonePayload): ()
    local body = ev.subject
    if body.alive and body.prototype == BODY then
        sync_thermal_state(body, false)
    end
end

-- `entity.initialize.done`: restore active field if placed running, sync
-- helium capacity immediately, dress glyph, and start the slow thermal loop.
function grav_smes_run.on_initialize(ev: EntityInitializeDonePayload): ()
    local body = ev.entity
    if body.prototype ~= BODY then
        return
    end
    if base_of(body.state) == ACTIVE then
        sim.property.set({
            subject = body,
            values = { internal_load = true, ["gravity_source.on"] = true },
        })
    end
    sync_thermal_state(body, false)
    show_status(body, nil)
    if is_piped_stage(body.state) then
        ensure_thermal_loop(body)
    end
end

return grav_smes_run
