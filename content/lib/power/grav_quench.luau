-- Gravity battery quench and dry Tesla arc discharge: cancelable 8 s overtemp
-- warning, pre-blast field collapse, flash-boil rupture, decompression-only
-- 18/37/39 radial blast, atomic 3x3 wreck, and pulsed Tesla arcing when dry.
local areas = require("@lib/areas")
local blast = require("@lib/blast")
local grav_smes_run = require("@lib/power/grav_smes_run")
local radio = require("@lib/radio")
local tesla_arc = require("@lib/tesla_arc")
local tuning = require("@lib/power/grav_battery_tuning")

local grav_quench = {}

export type QuenchStage = "idle" | "warning" | "committing" | "arcing"

export type QuenchEventPayload = {
    energy_j: number,
    boiled_l: number,
    devastation: number,
    heavy: number,
    light: number,
    x: number,
    y: number,
    z: number,
    actor: string,
}

type MatterPhase = "solid" | "liquid" | "gas" | "suspended"

type PendingBlast = {
    payload: QuenchEventPayload,
    origin: TileAddress,
    radii: tuning.QuenchRadii,
}

type PendingEventOrigin = {
    stage: string,
    x: number,
    y: number,
    z: number,
    origin: TileAddress,
}

local BODY = "grav_smes"
local WRECK = "grav_smes_wreck"
local MESSAGE = "lunatic/tfs:lib.grav_quench."
local FIELD_PREFIX = "lunatic/tfs:grav_quench."
local EVENT_PREFIX = "lunatic/tfs:grav_quench."
local QUENCH_TAG_PREFIX = "gq_"

-- Timing cadence for quench stages and initial dry Tesla arc beat.
local GRAVITY_DROP_BEAT_SECONDS = 0.8
local INWARD_PULL_BEAT_SECONDS = 0.3
local ARC_INITIAL_DELAY_SECONDS = 0.1
local ARC_RADIO_COOLDOWN_S = 15.0

-- Inward tug stays below glass-breaking strength (< 10) and well below the
-- 500-tile World Hold floor (radius <= 10 -> ~314 tiles) so it never steals
-- a hold or damages structures ahead of the main outward shockwave.
local INWARD_MIN_LIGHT_RADIUS = 4.0
local INWARD_MAX_RADIUS = 10
local INWARD_RADIUS_SHARE = 0.3
local INWARD_STRENGTH = 9.0
local INWARD_FALLOFF = 0.8

-- Engine `sim.matter.add_energy` clamps each call at 1 MJ; flash-boil energy
-- targets 5.5 K (just above helium's 5.19 K critical temperature) with a 15%
-- margin for below-boil L(T) so boiled liquid flashes cleanly into cold gas.
local ENERGY_CHUNK_J = 1_000_000.0
local MAX_ENERGY_CHUNKS = 64
local FLASH_TARGET_K = 5.5
local LATENT_SAFETY_FACTOR = 1.15

-- Heat exposure crossing `grav_smes`'s `quenched` structural threshold
-- (`capacity = 10000, heat = 1.0, remaining = 0.0 -> leaves = grav_smes_wreck`).
local QUENCH_EXPOSURE_HEAT = 20000.0

local CAUSE_PREFIX = "grav_quench"
local MAX_CAUSE_BYTES = 128
local MAX_LAST_EVENT_BYTES = 256
local LOCAL_WARNING_RADIUS = 12
local HOLD_NOTICE = "lunatic/tfs:ui.pause.calculating"
local WARNING_EFFECT = "lunatic/tfs:grav_quench_warning"
local FLASH_EFFECT = "lunatic/tfs:grav_quench_flash"
local WARNING_SOUND = "grav_quench_alarm"
local RUPTURE_SOUND = "grav_quench_rupture"

local RUPTURE_PHASES: { MatterPhase } =
    table.freeze({ "gas" :: MatterPhase, "liquid" :: MatterPhase })

grav_quench.EVENTS = table.freeze({
    WARNING = EVENT_PREFIX .. "warning",
    BEGIN = EVENT_PREFIX .. "begin",
    DONE = EVENT_PREFIX .. "done",
})

grav_quench.TIMERS = table.freeze({
    WARNING = "lunatic/tfs:grav_quench_warning_timer",
    RUPTURE = "lunatic/tfs:grav_quench_rupture_timer",
    DETONATE = "lunatic/tfs:grav_quench_detonate_timer",
    ARC = "lunatic/tfs:grav_quench_arc_timer",
})

grav_quench.FIELDS = table.freeze({
    STATE = FIELD_PREFIX .. "state",
    COMMIT_ENERGY_J = FIELD_PREFIX .. "commit_energy_j",
    COMMIT_BOILED_L = FIELD_PREFIX .. "commit_boiled_l",
    LAST_EVENT = FIELD_PREFIX .. "last_event",
    EVENT_STAGE = FIELD_PREFIX .. "event_stage",
    ARC_RADIO_NEXT_TICK = FIELD_PREFIX .. "arc_radio_next_tick",
    ARC_RADIO_ACTIVE = FIELD_PREFIX .. "arc_radio_active",
})

local EVENTS = grav_quench.EVENTS
local TIMERS = grav_quench.TIMERS
local FIELDS = grav_quench.FIELDS

local EVENT_SCHEMA: { [string]: string } = table.freeze(({
    energy_j = "f64",
    boiled_l = "f64",
    devastation = "f64",
    heavy = "f64",
    light = "f64",
    x = "i32",
    y = "i32",
    z = "i32",
    actor = "string",
} :: any) :: { [string]: string })

local EMPTY_PLACEHOLDERS: { string } = table.freeze({} :: { string })
local AREA_PLACEHOLDERS: { string } = table.freeze({ "area" })
local SECONDS_PLACEHOLDERS: { string } = table.freeze({ "seconds" })
local SECONDS_IN_AREA_PLACEHOLDERS: { string } = table.freeze({ "seconds", "area" })

local MESSAGE_SPECS: { grav_smes_run.MessageSpec } = table.freeze({
    table.freeze({ key = MESSAGE .. "warning_radio", placeholders = SECONDS_PLACEHOLDERS }),
    table.freeze({
        key = MESSAGE .. "warning_radio_in_area",
        placeholders = SECONDS_IN_AREA_PLACEHOLDERS,
    }),
    table.freeze({ key = MESSAGE .. "warning_local", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "canceled_radio", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "canceled_radio_in_area", placeholders = AREA_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "begin_radio", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "begin_radio_in_area", placeholders = AREA_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "arcing_radio", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "arcing_radio_in_area", placeholders = AREA_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "arcing_local", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({ key = MESSAGE .. "arcing_stopped_radio", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({
        key = MESSAGE .. "arcing_stopped_radio_in_area",
        placeholders = AREA_PLACEHOLDERS,
    }),
    table.freeze({ key = MESSAGE .. "arcing_to_quench_radio", placeholders = EMPTY_PLACEHOLDERS }),
    table.freeze({
        key = MESSAGE .. "arcing_to_quench_radio_in_area",
        placeholders = AREA_PLACEHOLDERS,
    }),
})

-- Pending main-blast entries and event origins awaiting completion (reset each round).
local quench_seq = 0
local pending_blasts: { [string]: PendingBlast } = {}
local pending_event_origins: { PendingEventOrigin } = {}

-- Every message key and placeholder list spoken by this module.
function grav_quench.message_specs(): { grav_smes_run.MessageSpec }
    return MESSAGE_SPECS
end

-- Declare quench entity fields and pack notification events at roster load.
function grav_quench.define(): ()
    sim.define("entity_field", FIELDS.STATE, {
        schema = { kind = "str", max_bytes = 32 },
        replicate = "server",
    })
    sim.define("entity_field", FIELDS.COMMIT_ENERGY_J, {
        schema = "float",
        replicate = "server",
    })
    sim.define("entity_field", FIELDS.COMMIT_BOILED_L, {
        schema = "float",
        replicate = "server",
    })
    sim.define("entity_field", FIELDS.LAST_EVENT, {
        schema = { kind = "str", max_bytes = MAX_LAST_EVENT_BYTES },
        replicate = "server",
    })
    sim.define("entity_field", FIELDS.EVENT_STAGE, {
        schema = "int",
        replicate = "server",
    })
    sim.define("entity_field", FIELDS.ARC_RADIO_NEXT_TICK, {
        schema = "int",
        replicate = "server",
    })
    sim.define("entity_field", FIELDS.ARC_RADIO_ACTIVE, {
        schema = "bool",
        replicate = "server",
    })
    sim.event(EVENTS.WARNING, { family = "notification", payload = EVENT_SCHEMA })
    sim.event(EVENTS.BEGIN, { family = "notification", payload = EVENT_SCHEMA })
    sim.event(EVENTS.DONE, { family = "notification", payload = EVENT_SCHEMA })
end

-- Clear round-local pending quench blast tracking on `round.bootstrap`.
function grav_quench.reset(): ()
    quench_seq = 0
    table.clear(pending_blasts)
    table.clear(pending_event_origins)
end

local function read_state(body: Handle): QuenchStage
    local raw = sim.field.get(body, FIELDS.STATE)
    if raw == "warning" or raw == "committing" or raw == "arcing" then
        return raw
    end
    return "idle"
end

local function read_float(body: Handle, key: string): number
    local raw = sim.field.get(body, key)
    return if type(raw) == "number" then raw else 0.0
end

local function read_int(body: Handle, key: string): number
    local raw = sim.field.get(body, key)
    return if type(raw) == "number" then raw // 1 else 0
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

local function sanitize_cause_actor(who: string): string
    local cleaned = string.gsub(who, "[%c]", "")
    return cleaned
end

local function build_cause(actor: string): string
    if actor == "" then
        return CAUSE_PREFIX
    end
    local cleaned = sanitize_cause_actor(actor)
    if cleaned == "" then
        return CAUSE_PREFIX
    end
    local prefix = CAUSE_PREFIX .. ":"
    local clipped = truncate_utf8(cleaned, MAX_CAUSE_BYTES - #prefix)
    if clipped == "" then
        return CAUSE_PREFIX
    end
    return prefix .. clipped
end

local function build_payload(
    energy_j: number,
    boiled_l: number,
    radii: tuning.QuenchRadii,
    at: TileAddress,
    actor: string
): QuenchEventPayload
    return {
        energy_j = energy_j,
        boiled_l = boiled_l,
        devastation = radii.devastation,
        heavy = radii.heavy,
        light = radii.light,
        x = at.x,
        y = at.y,
        z = at.z,
        actor = actor,
    }
end

local function flash_energy_j(
    energy_j: number,
    he: grav_smes_run.HeliumSnapshot,
    boiled_l: number
): number
    if energy_j <= 0.0 or not he.has_helium or boiled_l <= 0.0 then
        return 0.0
    end
    local delta_t = if FLASH_TARGET_K > he.temp_k then FLASH_TARGET_K - he.temp_k else 0.0
    local sensible_j = he.heat_capacity_j_per_k * delta_t
    local latent_j = boiled_l * tuning.BOIL_J_PER_L * LATENT_SAFETY_FACTOR
    local wanted_j = sensible_j + latent_j
    return if energy_j < wanted_j then energy_j else wanted_j
end

local function add_energy_chunked(body: Handle, joules: number): ()
    local remaining = joules
    for _ = 1, MAX_ENERGY_CHUNKS do
        if remaining <= 0.0 then
            break
        end
        local chunk = if remaining > ENERGY_CHUNK_J then ENERGY_CHUNK_J else remaining
        if sim.matter.add_energy({ owner = body, joules = chunk }) ~= nil then
            break
        end
        remaining -= chunk
    end
end

local function emit_quench_event(
    event: string,
    stage: string,
    payload: QuenchEventPayload,
    origin: TileAddress
): ()
    sim.emit(event, payload :: { [string]: any })
    pending_event_origins[#pending_event_origins + 1] = {
        stage = stage,
        x = payload.x,
        y = payload.y,
        z = payload.z,
        origin = origin,
    }
end

local function take_pending_origin(stage: string, x: number, y: number, z: number): TileAddress?
    for i, item in pending_event_origins do
        if item.stage == stage and item.x == x and item.y == y and item.z == z then
            table.remove(pending_event_origins, i)
            return item.origin
        end
    end
    return nil
end

local function find_structure_at(proto: string, origin: TileAddress): Handle?
    return sim.query.things({
        center = origin,
        shape = { circle = { radius = 0 } },
        filter = { prototype = proto, placement = "placed" },
        mode = "nearest",
    }).nearest
end

local function find_structure_coords(proto: string, x: number, y: number, z: number): Handle?
    for _, entity in sim.query.things({ filter = { prototype = proto, placement = "placed" } }).rows do
        if entity.alive then
            local tile = entity.tile
            if tile ~= nil and tile.x == x and tile.y == y and tile.z == z then
                return entity
            end
        end
    end
    return nil
end

local function record_event_audit(stage: string, stage_num: number, ev: QuenchEventPayload): ()
    local origin = take_pending_origin(stage, ev.x, ev.y, ev.z)
    local target: Handle?
    if origin ~= nil then
        target = if stage == "done"
            then find_structure_at(WRECK, origin) or find_structure_at(BODY, origin)
            else find_structure_at(BODY, origin)
    else
        target = if stage == "done"
            then find_structure_coords(WRECK, ev.x, ev.y, ev.z)
                or find_structure_coords(BODY, ev.x, ev.y, ev.z)
            else find_structure_coords(BODY, ev.x, ev.y, ev.z)
    end
    if target == nil or not target.alive then
        return
    end
    local summary = stage
        .. "|"
        .. ev.actor
        .. "|"
        .. tostring((ev.energy_j + 0.5) // 1)
        .. "|"
        .. tostring((ev.boiled_l * 10.0 + 0.5) // 1)
        .. "|"
        .. tostring((ev.light * 10.0 + 0.5) // 1)
    sim.field.set({
        entity = target,
        key = FIELDS.LAST_EVENT,
        value = truncate_utf8(summary, MAX_LAST_EVENT_BYTES),
    })
    sim.field.set({
        entity = target,
        key = FIELDS.EVENT_STAGE,
        value = stage_num,
    })
end

local function say_radio(body: Handle, name: string): ()
    local room = areas.name(body)
    local text = if room ~= nil
        then sim.msg(MESSAGE .. name .. "_in_area", { area = room })
        else sim.msg(MESSAGE .. name, {})
    sim.radio.say({
        speaker = body,
        channel = radio.channels.engineering,
        text = text,
    })
end

local function begin_warning(body: Handle, at: TileAddress, charge_j: number): ()
    sim.field.set({ entity = body, key = FIELDS.STATE, value = "warning" })
    grav_smes_run.set_fault_dress(body, true)
    sim.sound.play({ sound = WARNING_SOUND, at = at })
    sim.visual.emit({ effect = WARNING_EFFECT, at = at })
    sim.message.broadcast({
        at = at,
        radius = LOCAL_WARNING_RADIUS,
        message = sim.msg(MESSAGE .. "warning_local", {}),
    })
    local seconds = sim.qty(tuning.QUENCH_WARNING_SECONDS, "s", { precision = "integer" })
    local room = areas.name(body)
    local warning_text = if room ~= nil
        then sim.msg(MESSAGE .. "warning_radio_in_area", {
            seconds = seconds,
            area = room,
        })
        else sim.msg(MESSAGE .. "warning_radio", {
            seconds = seconds,
        })
    sim.radio.say({
        speaker = body,
        channel = radio.channels.engineering,
        text = warning_text,
    })
    local he = grav_smes_run.read_helium(body)
    local boiled_l = tuning.boilable_liters(charge_j, he.liquid_l)
    local radii = tuning.quench_radii(charge_j, boiled_l)
    local actor = grav_smes_run.last_touched_by(body) or ""
    emit_quench_event(
        EVENTS.WARNING,
        "warning",
        build_payload(charge_j, boiled_l, radii, at, actor),
        at
    )
    sim.timer.schedule({
        id = TIMERS.WARNING,
        scope = body,
        delay_seconds = tuning.QUENCH_WARNING_SECONDS,
    })
end

local function cancel_warning(body: Handle): ()
    sim.timer.cancel({ scope = body, id = TIMERS.WARNING })
    sim.field.set({ entity = body, key = FIELDS.STATE, value = "idle" })
    grav_smes_run.set_fault_dress(body, false)
    say_radio(body, "canceled_radio")
end

local function begin_arcing(body: Handle, at: TileAddress): ()
    sim.timer.cancel({ scope = body, id = TIMERS.WARNING })
    sim.field.set({ entity = body, key = FIELDS.STATE, value = "arcing" })
    grav_smes_run.set_fault_dress(body, true)
    local now = sim.tick()
    if now >= read_int(body, FIELDS.ARC_RADIO_NEXT_TICK) then
        sim.field.set({
            entity = body,
            key = FIELDS.ARC_RADIO_NEXT_TICK,
            value = now + sim.ticks(ARC_RADIO_COOLDOWN_S),
        })
        sim.field.set({ entity = body, key = FIELDS.ARC_RADIO_ACTIVE, value = true })
        sim.message.broadcast({
            at = at,
            radius = LOCAL_WARNING_RADIUS,
            message = sim.msg(MESSAGE .. "arcing_local", {}),
        })
        say_radio(body, "arcing_radio")
    end
    sim.timer.schedule({
        id = TIMERS.ARC,
        scope = body,
        delay_seconds = ARC_INITIAL_DELAY_SECONDS,
    })
end

local function stop_arcing(body: Handle): ()
    sim.timer.cancel({ scope = body, id = TIMERS.ARC })
    sim.field.set({ entity = body, key = FIELDS.STATE, value = "idle" })
    grav_smes_run.set_fault_dress(body, false)
    if sim.field.get(body, FIELDS.ARC_RADIO_ACTIVE) == true then
        sim.field.set({ entity = body, key = FIELDS.ARC_RADIO_ACTIVE, value = false })
        say_radio(body, "arcing_stopped_radio")
    end
end

-- `flow.store_excess.done`: the sole trigger for the quench warning, dry Tesla
-- arcing, and cooling/discharge cancellation.
function grav_quench.on_store_excess(ev: FlowStoreExcessDonePayload): ()
    local body = ev.subject
    if not body.alive or body.prototype ~= BODY then
        return
    end
    local stage = read_state(body)
    if ev.exceeded then
        if stage ~= "idle" then
            return
        end
        local he = grav_smes_run.read_helium(body)
        local boiled_l = tuning.boilable_liters(ev.charge_j, he.liquid_l)
        if boiled_l >= tuning.MIN_QUENCH_BOIL_L then
            begin_warning(body, ev.at, ev.charge_j)
        else
            begin_arcing(body, ev.at)
        end
    elseif stage == "warning" then
        cancel_warning(body)
    elseif stage == "arcing" then
        stop_arcing(body)
    end
end

-- `timer.fire` for `TIMERS.ARC`: pulse excess charge out as Tesla arcs until
-- drained to the store limit, or escalate to a quench warning if liquid arrives.
function grav_quench.on_arc_timer(ev: TimerFirePayload): ()
    if ev.timer ~= TIMERS.ARC then
        return
    end
    local body = ev.scope_entity
    if body == nil or not body.alive or body.prototype ~= BODY then
        return
    end
    if read_state(body) ~= "arcing" then
        return
    end
    local snap = grav_smes_run.sync_thermal(body)
    if snap == nil or not snap.excess then
        stop_arcing(body)
        return
    end
    local at = body.tile
    if at == nil then
        stop_arcing(body)
        return
    end
    local he = grav_smes_run.read_helium(body)
    local boiled_l = tuning.boilable_liters(snap.charge_j, he.liquid_l)
    if boiled_l >= tuning.MIN_QUENCH_BOIL_L then
        sim.timer.cancel({ scope = body, id = TIMERS.ARC })
        sim.field.set({ entity = body, key = FIELDS.ARC_RADIO_ACTIVE, value = false })
        say_radio(body, "arcing_to_quench_radio")
        begin_warning(body, at, snap.charge_j)
        return
    end
    local excess_j = snap.charge_j - snap.capacity_limit_j
    if excess_j <= 0.0 then
        stop_arcing(body)
        return
    end
    local drain_j = if excess_j > tuning.ARC_PACKET_J
        then (if excess_j - tuning.ARC_PACKET_J < tuning.ARC_MIN_PACKET_J
            then excess_j
            else tuning.ARC_PACKET_J)
        else excess_j
    local drained_j = grav_smes_run.drain_charge(body, drain_j)
    if drained_j <= 0.0 then
        stop_arcing(body)
        return
    end
    if drained_j >= tuning.ARC_CUTOFF_J then
        tesla_arc.zap({
            source = body,
            origin = at,
            power_j = drained_j,
            range = tuning.ARC_RANGE,
            cutoff_j = tuning.ARC_CUTOFF_J,
            mob_damage = true,
            mob_stun = true,
            metal_damage = true,
            allow_forks = true,
        })
    end
    if snap.charge_j - drained_j > snap.capacity_limit_j + 1e-3 then
        sim.timer.schedule({
            id = TIMERS.ARC,
            scope = body,
            delay_seconds = tuning.ARC_INTERVAL_SECONDS,
        })
    else
        stop_arcing(body)
    end
end

-- `timer.fire` for `TIMERS.WARNING`: re-verify live excess and liquid helium,
-- drop into arcing if dry, else stop the field and wait a beat before rupture.
function grav_quench.on_warning_timer(ev: TimerFirePayload): ()
    if ev.timer ~= TIMERS.WARNING then
        return
    end
    local body = ev.scope_entity
    if body == nil or not body.alive or body.prototype ~= BODY then
        return
    end
    if read_state(body) ~= "warning" then
        return
    end
    local snap = grav_smes_run.sync_thermal(body)
    if snap == nil or not snap.excess then
        cancel_warning(body)
        return
    end
    local at = body.tile
    if at == nil then
        return
    end
    local energy_j = snap.charge_j
    local he = grav_smes_run.read_helium(body)
    local boiled_l = tuning.boilable_liters(energy_j, he.liquid_l)
    if boiled_l < tuning.MIN_QUENCH_BOIL_L then
        begin_arcing(body, at)
        return
    end
    sim.field.set({ entity = body, key = FIELDS.STATE, value = "committing" })
    grav_smes_run.force_field_stop(body)
    sim.sound.play({ sound = WARNING_SOUND, at = at })
    sim.visual.emit({ effect = WARNING_EFFECT, at = at })
    say_radio(body, "begin_radio")
    local radii = tuning.quench_radii(energy_j, boiled_l)
    local actor = grav_smes_run.last_touched_by(body) or ""
    emit_quench_event(EVENTS.BEGIN, "begin", build_payload(energy_j, boiled_l, radii, at, actor), at)
    sim.timer.schedule({
        id = TIMERS.RUPTURE,
        scope = body,
        delay_seconds = GRAVITY_DROP_BEAT_SECONDS,
    })
end

-- `timer.fire` for `TIMERS.RUPTURE`: drain charge, flash liquid helium to cold
-- gas, rupture cryostat into the bay, and fire the brief inward tug.
function grav_quench.on_rupture_timer(ev: TimerFirePayload): ()
    if ev.timer ~= TIMERS.RUPTURE then
        return
    end
    local body = ev.scope_entity
    if body == nil or not body.alive or body.prototype ~= BODY then
        return
    end
    if read_state(body) ~= "committing" then
        return
    end
    local at = body.tile
    if at == nil then
        return
    end
    local store = sim.flow.store(body)
    local energy_j = if store ~= nil then store.charge_j else 0.0
    local he = grav_smes_run.read_helium(body)
    grav_smes_run.drain_charge(body, energy_j)
    local boiled_l = tuning.boilable_liters(energy_j, he.liquid_l)
    local radii = tuning.quench_radii(energy_j, boiled_l)
    sim.field.set({ entity = body, key = FIELDS.COMMIT_ENERGY_J, value = energy_j })
    sim.field.set({ entity = body, key = FIELDS.COMMIT_BOILED_L, value = boiled_l })

    local flash_j = flash_energy_j(energy_j, he, boiled_l)
    if flash_j > 0.0 then
        add_energy_chunked(body, flash_j)
    end
    local vent = grav_smes_run.vent_tile(body) or at
    if he.vessel_total_moles > 0.0 then
        if sim.matter_read(vent.matter) ~= nil then
            sim.matter.transfer({
                from = body,
                to = vent.matter,
                amount = "all",
                phases = RUPTURE_PHASES,
            })
        else
            sim.matter.extract({
                owner = body,
                amount = "all",
                phases = RUPTURE_PHASES,
            })
        end
    end
    sim.sound.play({ sound = RUPTURE_SOUND, at = vent })
    sim.visual.emit({ effect = FLASH_EFFECT, at = at })

    if radii.light >= INWARD_MIN_LIGHT_RADIUS then
        local pull_r = math.ceil(radii.light * INWARD_RADIUS_SHARE)
        if pull_r < 2 then
            pull_r = 2
        elseif pull_r > INWARD_MAX_RADIUS then
            pull_r = INWARD_MAX_RADIUS
        end
        local actor = grav_smes_run.last_touched_by(body) or ""
        blast.fire(at, {
            radius = pull_r,
            strength = INWARD_STRENGTH,
            falloff = INWARD_FALLOFF,
            level_cost = INWARD_FALLOFF,
            inward = true,
            damage_scale = 0,
            cause = build_cause(actor),
        })
    end
    sim.timer.schedule({
        id = TIMERS.DETONATE,
        scope = body,
        delay_seconds = INWARD_PULL_BEAT_SECONDS,
    })
end

-- `timer.fire` for `TIMERS.DETONATE`: convert the battery atomically into its
-- 3x3 wreck and fire the unclamped 18/37/39 outward radial blast wave.
function grav_quench.on_detonate_timer(ev: TimerFirePayload): ()
    if ev.timer ~= TIMERS.DETONATE then
        return
    end
    local body = ev.scope_entity
    if body == nil or not body.alive or body.prototype ~= BODY then
        return
    end
    if read_state(body) ~= "committing" then
        return
    end
    local at = body.tile
    if at == nil then
        return
    end
    local energy_j = read_float(body, FIELDS.COMMIT_ENERGY_J)
    local boiled_l = read_float(body, FIELDS.COMMIT_BOILED_L)
    local actor = grav_smes_run.last_touched_by(body) or ""
    local radii = tuning.quench_radii(energy_j, boiled_l)
    local cause = build_cause(actor)
    local payload = build_payload(energy_j, boiled_l, radii, at, actor)

    -- Trigger `grav_smes`'s `quenched` structural threshold so it despawns and
    -- leaves `grav_smes_wreck` (preserving facing, even over space) BEFORE the
    -- outward shockwave runs.
    sim.structural.expose({ target = body, heat = QUENCH_EXPOSURE_HEAT })

    if radii.light >= 1.0 then
        quench_seq += 1
        local tag = QUENCH_TAG_PREFIX .. tostring(quench_seq)
        pending_blasts[tag] = {
            payload = payload,
            origin = at,
            radii = radii,
        }
        local refused = blast.apply(at, radii, cause, HOLD_NOTICE, tag)
        if refused ~= nil then
            pending_blasts[tag] = nil
            emit_quench_event(EVENTS.DONE, "done", payload, at)
        end
    else
        emit_quench_event(EVENTS.DONE, "done", payload, at)
    end
end

-- `force.radial.done`: cast flash/sound/fire on completion and emit
-- `grav_quench.done` once the main quench wave finishes (including after a
-- staged World Hold).
function grav_quench.on_radial_done(ev: ForceRadialDonePayload): ()
    local tag = blast.token_tag(ev.token)
    if tag == nil then
        return
    end
    local entry = pending_blasts[tag]
    if entry == nil then
        return
    end
    pending_blasts[tag] = nil
    if ev.result == "done" then
        blast.cast(entry.origin, entry.radii)
    end
    emit_quench_event(EVENTS.DONE, "done", entry.payload, entry.origin)
end

function grav_quench.on_event_warning(ev: QuenchEventPayload): ()
    record_event_audit("warning", 1, ev)
end

function grav_quench.on_event_begin(ev: QuenchEventPayload): ()
    record_event_audit("begin", 2, ev)
end

function grav_quench.on_event_done(ev: QuenchEventPayload): ()
    record_event_audit("done", 3, ev)
end

return grav_quench
