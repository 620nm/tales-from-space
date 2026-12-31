-- Shared radiological instrument runtime: handheld Geiger counter audio ticker
-- and scanning, wearable shift dose badge readouts/resets, and wall-mounted
-- radiation alarm threshold handling and shutter interlocking.
local areas = require("@lib/areas")

local instruments = {}

export type GeigerBand = "off" | "idle" | "low" | "med" | "high" | "extreme"
export type BadgeBand = "idle" | "warn" | "exposed"
export type AlarmLevel = "normal" | "warning" | "hazard"
export type AlarmFace = "off" | AlarmLevel

export type GeigerRecord = {
    on: boolean,
    rate_sv_s: number,
    rate_hz: number,
}

export type AlarmRecord = {
    armed: boolean,
    level: AlarmLevel,
    trips: number,
}

type FilmSummary = {
    moles: number,
    substances: { string },
}

type MessageArgs = { [string]: string | number | boolean | Quantity }

-- Geiger counter calibration (content/radiations.luau, docs/RADIATION.md):
--   * Linear sensitivity 2.0e5 counts/s per Sv/s (~0.50 Hz at 1 g Ra-226 at 1 m,
--     ~0.98 Hz at 40 mol UF6 at 1 m, exact 2x scaling when any source doubles).
--   * Continuous buzz cross-fade above 40 Hz (~0.72 Sv/h, med/high hazard).
--   * Polling timer runs ONLY while switched ON (0.5 s cadence; canceled on OFF).
instruments.GEIGER_CPS_PER_SV_S = 200000.0
instruments.GEIGER_CONTINUOUS_ABOVE_HZ = 40.0
instruments.GEIGER_MAX_RATE_HZ = 100000.0
instruments.GEIGER_POLL_SECONDS = 0.5
instruments.GEIGER_PITCH_JITTER = 0.08

instruments.GEIGER_LOW_SV_S = 1e-6 -- 3.6 mSv/h
instruments.GEIGER_MED_SV_S = 1e-4 -- 360 mSv/h
instruments.GEIGER_HIGH_SV_S = 1e-3 -- 3.6 Sv/h
instruments.GEIGER_EXTREME_SV_S = 1e-2 -- 36 Sv/h

-- Shift dose badge thresholds (ICRP Publication 103 / NRC occupational limits):
--   * 5 mSv (0.005 Sv) ALARA caution -> amber (`warn`).
--   * 50 mSv (0.05 Sv) shift exposure limit -> red (`exposed`).
instruments.BADGE_WARN_SV = 0.005
instruments.BADGE_EXPOSED_SV = 0.05

-- Wall radiation alarm thresholds (rate_sv_s):
--   * 1e-5 Sv/s (36 mSv/h) -> warning (above normal 40 mol UF6 storage bay).
--   * 1e-3 Sv/s (3.6 Sv/h) -> hazard siren and linked shutter interlock.
instruments.ALARM_WARNING_SV_S = 1e-5
instruments.ALARM_HAZARD_SV_S = 1e-3

instruments.GEIGER_STATE_FIELD = "lunatic/tfs:geiger_state"
instruments.ALARM_STATE_FIELD = "lunatic/tfs:radiation_alarm_state"
instruments.GEIGER_POLL_TIMER = "lunatic/tfs:geiger_poll"
instruments.ALARM_CLOSE_REQUEST = "lunatic/tfs:radiation_alarm/close"
instruments.ALARM_PROTOTYPE = "radiation_alarm"

local MSG_PREFIX = "lunatic/tfs:lib.radiation.instruments."
local MSG_GEIGER_ON = MSG_PREFIX .. "geiger_on"
local MSG_GEIGER_OFF = MSG_PREFIX .. "geiger_off"
local MSG_GEIGER_OFF_REFUSE = MSG_PREFIX .. "geiger_off_refuse"
local MSG_GEIGER_OUT_OF_REACH = MSG_PREFIX .. "geiger_out_of_reach"
local MSG_GEIGER_SCAN_CLEAN = MSG_PREFIX .. "geiger_scan_clean"
local MSG_GEIGER_SCAN_RATE = MSG_PREFIX .. "geiger_scan_rate"
local MSG_GEIGER_SCAN_TILE_CLEAN = MSG_PREFIX .. "geiger_scan_tile_clean"
local MSG_GEIGER_SCAN_TILE_RATE = MSG_PREFIX .. "geiger_scan_tile_rate"
local MSG_GEIGER_FILM_CLEAN = MSG_PREFIX .. "geiger_film_clean"
local MSG_GEIGER_FILM_DETECTED = MSG_PREFIX .. "geiger_film_detected"
local MSG_GEIGER_EXAMINE_OFF = MSG_PREFIX .. "geiger_examine_off"
local MSG_GEIGER_EXAMINE_ON = MSG_PREFIX .. "geiger_examine_on"

local MSG_BADGE_READ_IDLE = MSG_PREFIX .. "badge_read_idle"
local MSG_BADGE_READ_WARN = MSG_PREFIX .. "badge_read_warn"
local MSG_BADGE_READ_EXPOSED = MSG_PREFIX .. "badge_read_exposed"
local MSG_BADGE_RESET = MSG_PREFIX .. "badge_reset"

local MSG_ALARM_ARMED = MSG_PREFIX .. "alarm_armed"
local MSG_ALARM_SILENCED = MSG_PREFIX .. "alarm_silenced"
local MSG_ALARM_HAZARD_BROADCAST = MSG_PREFIX .. "alarm_hazard_broadcast"
local MSG_ALARM_HAZARD_BROADCAST_IN_AREA = MSG_PREFIX .. "alarm_hazard_broadcast_in_area"
local MSG_ALARM_EXAMINE_OFF = MSG_PREFIX .. "alarm_examine_off"
local MSG_ALARM_EXAMINE_NORMAL = MSG_PREFIX .. "alarm_examine_normal"
local MSG_ALARM_EXAMINE_WARNING = MSG_PREFIX .. "alarm_examine_warning"
local MSG_ALARM_EXAMINE_HAZARD = MSG_PREFIX .. "alarm_examine_hazard"

local ZERO_PLACEHOLDER_MESSAGES: { string } = table.freeze({
    MSG_GEIGER_ON,
    MSG_GEIGER_OFF,
    MSG_GEIGER_OFF_REFUSE,
    MSG_GEIGER_SCAN_TILE_CLEAN,
    MSG_GEIGER_EXAMINE_OFF,
    MSG_BADGE_RESET,
    MSG_ALARM_ARMED,
    MSG_ALARM_SILENCED,
    MSG_ALARM_EXAMINE_OFF,
})

local shutter_protos_table: { [string]: boolean } = {
    lead_shutter = true,
    shutters = true,
    blast_door = true,
}
local SHUTTER_PROTOS: { [string]: boolean } = table.freeze(shutter_protos_table)

local ALARM_BROADCAST_RADIUS = 8
local RATE_EPSILON_HZ = 1e-6
local FILM_EPSILON_MOL = 1e-9
local MAX_CUSTODY_DEPTH = 8
local SECONDS_PER_HOUR = 3600.0

local shared_registered = false
local alarm_registered = false

-- Opaque AudioTickerHandle cache only; authoritative ON/OFF and measured rates
-- live in `GEIGER_STATE_FIELD` and the entity's appearance state.
local active_tickers: { [string]: { entity: Handle, handle: AudioTickerHandle } } = {}

local function send_msg(recipient: Handle, key: string, args: MessageArgs): ()
    sim.message.send({
        recipient = recipient,
        message = sim.msg(key, args),
    })
end

local function entity_label(target: Handle): string
    return target.name or target.prototype or target.base or "?"
end

local function site_of(entity: Handle): TileAddress?
    local cur: Handle? = entity
    for _ = 1, MAX_CUSTODY_DEPTH do
        if cur == nil or not cur.alive then
            return nil
        end
        local at = cur.tile or cur.site
        if at ~= nil then
            return at
        end
        cur = sim.custody.holder(cur)
    end
    return nil
end

local function format_dose_rate(rate_sv_s: number): Quantity
    local sv_per_hour = if rate_sv_s > 0 then rate_sv_s * SECONDS_PER_HOUR else 0.0
    return sim.qty(sv_per_hour, "custom", {
        symbol = "Sv/h",
        scale = "micro_to_kilo",
        trim_decimals = 2,
    })
end

local function format_sv(total_sv: number): Quantity
    local safe = if total_sv > 0 then total_sv else 0.0
    return sim.qty(safe, "custom", {
        symbol = "Sv",
        scale = "micro_to_kilo",
        trim_decimals = 2,
    })
end

local function format_gy(total_gy: number): Quantity
    local safe = if total_gy > 0 then total_gy else 0.0
    return sim.qty(safe, "custom", {
        symbol = "Gy",
        scale = "micro_to_kilo",
        trim_decimals = 2,
    })
end

local function compute_geiger_rate_hz(rate_sv_s: number): number
    if rate_sv_s ~= rate_sv_s or rate_sv_s <= 0.0 then
        return 0.0
    end
    local hz = rate_sv_s * instruments.GEIGER_CPS_PER_SV_S
    if hz > instruments.GEIGER_MAX_RATE_HZ then
        return instruments.GEIGER_MAX_RATE_HZ
    end
    return hz
end

local function geiger_band_for_rate(rate_sv_s: number): GeigerBand
    if rate_sv_s >= instruments.GEIGER_EXTREME_SV_S then
        return "extreme"
    elseif rate_sv_s >= instruments.GEIGER_HIGH_SV_S then
        return "high"
    elseif rate_sv_s >= instruments.GEIGER_MED_SV_S then
        return "med"
    elseif rate_sv_s >= instruments.GEIGER_LOW_SV_S then
        return "low"
    end
    return "idle"
end

local function read_geiger_record(counter: Handle): GeigerRecord
    local raw = sim.field.get(counter, instruments.GEIGER_STATE_FIELD)
    if type(raw) == "table" then
        local rec = raw :: { [string]: unknown }
        if type(rec.on) == "boolean" then
            return {
                on = rec.on,
                rate_sv_s = if type(rec.rate_sv_s) == "number" then rec.rate_sv_s else 0.0,
                rate_hz = if type(rec.rate_hz) == "number" then rec.rate_hz else 0.0,
            }
        end
    end
    local state_on = counter.state ~= nil and counter.state ~= "off"
    return { on = state_on, rate_sv_s = 0.0, rate_hz = 0.0 }
end

local function write_geiger_record(counter: Handle, rec: GeigerRecord): ()
    sim.field.set({
        entity = counter,
        key = instruments.GEIGER_STATE_FIELD,
        value = rec,
    })
end

local function stop_geiger_ticker(counter: Handle): ()
    local key = tostring(counter)
    local entry = active_tickers[key]
    if entry ~= nil then
        active_tickers[key] = nil
        sim.sound.ticker.stop(entry.handle)
    end
end

local function start_geiger_ticker(counter: Handle, rate_hz: number): ()
    local key = tostring(counter)
    local started = sim.sound.ticker.start(counter, {
        sound = "geiger_click",
        rate_hz = rate_hz,
        cadence = "random",
        continuous_sound = "geiger_buzz",
        continuous_above_hz = instruments.GEIGER_CONTINUOUS_ABOVE_HZ,
        pitch_jitter = instruments.GEIGER_PITCH_JITTER,
    })
    if started.handle ~= nil then
        active_tickers[key] = { entity = counter, handle = started.handle }
    end
end

local function schedule_geiger_poll(counter: Handle): ()
    sim.timer.schedule({
        id = instruments.GEIGER_POLL_TIMER,
        scope = counter,
        delay_seconds = instruments.GEIGER_POLL_SECONDS,
        payload = nil,
    })
end

local function sync_geiger_reading(counter: Handle, force_start: boolean): GeigerRecord
    local reading = sim.radiation.read(counter)
    local rate_sv_s = if reading ~= nil then reading.rate_sv_s else 0.0
    local rate_hz = compute_geiger_rate_hz(rate_sv_s)
    local band = geiger_band_for_rate(rate_sv_s)
    local prev = read_geiger_record(counter)
    local next_rec: GeigerRecord = {
        on = true,
        rate_sv_s = rate_sv_s,
        rate_hz = rate_hz,
    }

    if
        force_start
        or not prev.on
        or math.abs(prev.rate_hz - rate_hz) > RATE_EPSILON_HZ
        or math.abs(prev.rate_sv_s - rate_sv_s) > 1e-12
    then
        write_geiger_record(counter, next_rec)
    end

    if counter.state ~= band then
        sim.appearance.set_state({ entity = counter, state = band })
    end

    local key = tostring(counter)
    local entry = active_tickers[key]
    if entry == nil then
        start_geiger_ticker(counter, rate_hz)
    elseif force_start or math.abs(prev.rate_hz - rate_hz) > RATE_EPSILON_HZ then
        local refusal = sim.sound.ticker.set_rate(entry.handle, rate_hz)
        if refusal == "unknown_handle" then
            active_tickers[key] = nil
            start_geiger_ticker(counter, rate_hz)
        end
    end

    return next_rec
end

local function set_geiger_power(counter: Handle, on: boolean, at: TileAddress?): ()
    local sound_at = at or site_of(counter)
    if sound_at ~= nil then
        sim.sound.play({ sound = "click", at = sound_at })
    end
    if on then
        sync_geiger_reading(counter, true)
        schedule_geiger_poll(counter)
    else
        sim.timer.cancel({ scope = counter, id = instruments.GEIGER_POLL_TIMER })
        stop_geiger_ticker(counter)
        write_geiger_record(counter, { on = false, rate_sv_s = 0.0, rate_hz = 0.0 })
        if counter.state ~= "off" then
            sim.appearance.set_state({ entity = counter, state = "off" })
        end
    end
end

local function append_film_substances(
    film: FilmRead?,
    seen: { [string]: boolean },
    names: { string }
): number
    if film == nil or film.moles <= FILM_EPSILON_MOL then
        return 0.0
    end
    for _, sub in film.substances do
        if sub.moles > FILM_EPSILON_MOL and not seen[sub.id] then
            seen[sub.id] = true
            names[#names + 1] = sub.id
        end
    end
    return film.moles
end

local function read_target_film(target: Handle): FilmSummary
    local seen: { [string]: boolean } = {}
    local names: { string } = {}
    local total_moles = append_film_substances(sim.film.read(target), seen, names)
    if target.kind == "body" then
        local carried = sim.inventory(target, { nested = false })
        for i = 1, #carried do
            local row = carried[i]
            if row.location.kind == "worn" or row.location.equipment_slot ~= nil then
                total_moles += append_film_substances(sim.film.read(row.item), seen, names)
            end
        end
    end
    table.sort(names)
    return { moles = total_moles, substances = names }
end

local function report_entity_scan(user: Handle, target: Handle, at: TileAddress): ()
    local label = entity_label(target)
    local reading = sim.radiation.read(target)
    local rate_sv_s = if reading ~= nil then reading.rate_sv_s else 0.0
    if rate_sv_s > 0.0 then
        send_msg(user, MSG_GEIGER_SCAN_RATE, {
            subject = label,
            rate = format_dose_rate(rate_sv_s),
        })
    else
        send_msg(user, MSG_GEIGER_SCAN_CLEAN, { subject = label })
    end

    local film = read_target_film(target)
    if film.moles > FILM_EPSILON_MOL and #film.substances > 0 then
        send_msg(user, MSG_GEIGER_FILM_DETECTED, {
            subject = label,
            moles = sim.qty(film.moles, "mol", { trim_decimals = 3 }),
            substances = table.concat(film.substances, ", "),
        })
    else
        send_msg(user, MSG_GEIGER_FILM_CLEAN, { subject = label })
    end
    sim.sound.play({ sound = "geiger_click", at = at })
end

local function badge_band_for_total(total_sv: number): BadgeBand
    if total_sv >= instruments.BADGE_EXPOSED_SV then
        return "exposed"
    elseif total_sv >= instruments.BADGE_WARN_SV then
        return "warn"
    end
    return "idle"
end

local function badge_message_key(band: BadgeBand): string
    if band == "exposed" then
        return MSG_BADGE_READ_EXPOSED
    elseif band == "warn" then
        return MSG_BADGE_READ_WARN
    end
    return MSG_BADGE_READ_IDLE
end

local function sync_badge_state(badge: Handle): (number, number, BadgeBand)
    local reading = sim.radiation.read(badge)
    local total_sv = if reading ~= nil and reading.total_sv ~= nil then reading.total_sv else 0.0
    local total_gy = if reading ~= nil and reading.total_gy ~= nil then reading.total_gy else 0.0
    local band = badge_band_for_total(total_sv)
    if badge.state ~= band then
        sim.appearance.set_state({ entity = badge, state = band })
    end
    return total_sv, total_gy, band
end

local function alarm_level_for_rate(rate_sv_s: number): AlarmLevel
    if rate_sv_s >= instruments.ALARM_HAZARD_SV_S then
        return "hazard"
    elseif rate_sv_s >= instruments.ALARM_WARNING_SV_S then
        return "warning"
    end
    return "normal"
end

local function read_alarm_record(alarm: Handle): AlarmRecord
    local raw = sim.field.get(alarm, instruments.ALARM_STATE_FIELD)
    if type(raw) == "table" then
        local rec = raw :: { [string]: unknown }
        local armed = if type(rec.armed) == "boolean" then rec.armed else alarm.state ~= "off"
        local level: AlarmLevel = if rec.level == "hazard"
            then "hazard"
            elseif rec.level == "warning" then "warning"
            else "normal"
        local trips = if type(rec.trips) == "number" then rec.trips else 0
        return { armed = armed, level = level, trips = trips }
    end
    local state = alarm.state
    if state == "off" then
        return { armed = false, level = "normal", trips = 0 }
    elseif state == "hazard" then
        return { armed = true, level = "hazard", trips = 0 }
    elseif state == "warning" then
        return { armed = true, level = "warning", trips = 0 }
    end
    return { armed = true, level = "normal", trips = 0 }
end

local function write_alarm_record(alarm: Handle, rec: AlarmRecord): ()
    sim.field.set({
        entity = alarm,
        key = instruments.ALARM_STATE_FIELD,
        value = rec,
    })
end

local function is_shutter_barrier(entity: Handle): boolean
    local proto = entity.base or entity.prototype
    return proto ~= nil and SHUTTER_PROTOS[proto] == true
end

local function close_linked_shutters(alarm: Handle, link: LinkState?): number
    local seen: { [string]: boolean } = {}
    local closed = 0

    local function try_close(candidate: Handle): ()
        if not candidate.alive or not is_shutter_barrier(candidate) then
            return
        end
        local key = tostring(candidate)
        if seen[key] then
            return
        end
        seen[key] = true
        local door = sim.door.state(candidate)
        if door ~= nil and door.open and not door.moving then
            local refusal = sim.door.close({
                subject = candidate,
                request_id = instruments.ALARM_CLOSE_REQUEST,
            })
            if refusal == nil then
                closed += 1
            end
        end
    end

    for _, recipient in sim.link.recipients(alarm) do
        try_close(recipient.entity)
    end
    if link ~= nil and not link.suspended and link.parent ~= nil then
        local parent = link.parent
        for _, node in sim.query.link_reach(alarm) do
            if is_shutter_barrier(node) then
                local node_link = sim.link_state(node)
                if node_link ~= nil and not node_link.suspended and node_link.parent == parent then
                    try_close(node)
                end
            end
        end
    end
    return closed
end

local function emit_alarm_network(
    alarm: Handle,
    link: LinkState?,
    level: "warning" | "hazard" | "clear",
    rate_sv_s: number
): ()
    if link == nil or link.suspended or link.parent == nil then
        return
    end
    sim.link.emit({
        subject = alarm,
        payload = {
            kind = "radiation.alarm",
            level = level,
            rate_sv_s = rate_sv_s,
        },
    })
end

local function trigger_alarm_hazard(alarm: Handle, at: TileAddress, rate_sv_s: number): ()
    local rec = read_alarm_record(alarm)
    if rec.level == "hazard" then
        return
    end
    rec.armed = true
    rec.level = "hazard"
    rec.trips += 1
    write_alarm_record(alarm, rec)
    if alarm.state ~= "hazard" then
        sim.appearance.set_state({ entity = alarm, state = "hazard" })
    end
    sim.sound.play({ sound = "radiation_alarm", at = at })
    local room = areas.name(at)
    local broadcast_msg = if room ~= nil
        then sim.msg(MSG_ALARM_HAZARD_BROADCAST_IN_AREA, {
            area = room,
            rate = format_dose_rate(rate_sv_s),
        })
        else sim.msg(MSG_ALARM_HAZARD_BROADCAST, {
            rate = format_dose_rate(rate_sv_s),
        })
    sim.message.broadcast({
        at = at,
        radius = ALARM_BROADCAST_RADIUS,
        message = broadcast_msg,
    })
    local link = sim.link_state(alarm)
    emit_alarm_network(alarm, link, "hazard", rate_sv_s)
    close_linked_shutters(alarm, link)
end

local function on_geiger_poll(ev: TimerFirePayload): ()
    local counter = ev.scope_entity
    if counter == nil or not counter.alive then
        return
    end
    local rec = read_geiger_record(counter)
    if not rec.on then
        stop_geiger_ticker(counter)
        return
    end
    sync_geiger_reading(counter, false)
    schedule_geiger_poll(counter)
end

local function on_entity_despawn(ev: EntityDespawnDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    for key, entry in active_tickers do
        if not entry.entity.alive then
            active_tickers[key] = nil
        end
    end
end

local function on_round_reset(): ()
    table.clear(active_tickers)
end

function instruments.on_geiger_self_use(ev: InteractionUsePayload): boolean
    local counter = ev.subject
    local user = ev.actor
    local rec = read_geiger_record(counter)
    local next_on = not rec.on
    set_geiger_power(counter, next_on, ev.at)
    send_msg(user, if next_on then MSG_GEIGER_ON else MSG_GEIGER_OFF, {})
    return true
end

function instruments.on_geiger_scan_body(
    ev: AttackSwingPayload
): boolean | { replaced: boolean }
    local counter = ev.implement
    if counter == nil or not counter.alive then
        return { replaced = false }
    end
    local user = ev.actor
    local target = ev.target
    if not read_geiger_record(counter).on then
        send_msg(user, MSG_GEIGER_OFF_REFUSE, {})
        return true
    end
    if not sim.entity.in_reach(user, target, user) then
        send_msg(user, MSG_GEIGER_OUT_OF_REACH, { subject = entity_label(target) })
        return true
    end
    report_entity_scan(user, target, ev.at)
    return true
end

function instruments.on_geiger_scan_target(
    ev: InteractionUsePayload
): boolean | { replaced: boolean } | { refused: string }
    local counter = ev.subject
    local user = ev.actor
    if not read_geiger_record(counter).on then
        return { refused = MSG_GEIGER_OFF_REFUSE }
    end
    local claim = ev.claim
    local target = (if claim ~= nil then claim.entity else nil) or ev.target
    if target ~= nil and target.alive then
        report_entity_scan(user, target, ev.at)
        return true
    end
    local reading = sim.radiation.read(ev.at)
    local rate_sv_s = if reading ~= nil then reading.rate_sv_s else 0.0
    if rate_sv_s > 0.0 then
        send_msg(user, MSG_GEIGER_SCAN_TILE_RATE, { rate = format_dose_rate(rate_sv_s) })
    else
        send_msg(user, MSG_GEIGER_SCAN_TILE_CLEAN, {})
    end
    sim.sound.play({ sound = "geiger_click", at = ev.at })
    return true
end

function instruments.on_geiger_threshold(ev: RadiationThresholdDonePayload): ()
    local counter = ev.subject
    if not counter.alive then
        return
    end
    if not read_geiger_record(counter).on then
        return
    end
    sync_geiger_reading(counter, false)
end

function instruments.on_geiger_examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local counter = ev.subject
    if counter == nil or not counter.alive then
        return { lines = lines }
    end
    local rec = read_geiger_record(counter)
    if not rec.on then
        lines[#lines + 1] = {
            key = "geiger_status",
            message = sim.msg(MSG_GEIGER_EXAMINE_OFF, {}),
        }
        return { lines = lines }
    end
    local reading = sim.radiation.read(counter)
    local rate_sv_s = if reading ~= nil then reading.rate_sv_s else rec.rate_sv_s
    local rate_hz = compute_geiger_rate_hz(rate_sv_s)
    lines[#lines + 1] = {
        key = "geiger_status",
        message = sim.msg(MSG_GEIGER_EXAMINE_ON, {
            rate = format_dose_rate(rate_sv_s),
            clicks = sim.qty(rate_hz, "hz", { trim_decimals = 1 }),
        }),
    }
    return { lines = lines }
end

function instruments.on_badge_self_use(ev: InteractionUsePayload): boolean
    local badge = ev.subject
    local user = ev.actor
    if ev.gesture == "alt_primary" then
        local refusal = sim.radiation.reset_receiver(badge)
        if refusal == nil then
            if badge.state ~= "idle" then
                sim.appearance.set_state({ entity = badge, state = "idle" })
            end
            sim.sound.play({ sound = "click", at = ev.at })
            send_msg(user, MSG_BADGE_RESET, {})
        end
        return true
    end
    local total_sv, total_gy, band = sync_badge_state(badge)
    send_msg(user, badge_message_key(band), {
        total_sv = format_sv(total_sv),
        total_gy = format_gy(total_gy),
    })
    return true
end

function instruments.on_badge_threshold(ev: RadiationThresholdDonePayload): ()
    local badge = ev.subject
    if not badge.alive then
        return
    end
    sync_badge_state(badge)
end

function instruments.on_badge_examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local badge = ev.subject
    if badge == nil or not badge.alive then
        return { lines = lines }
    end
    local reading = sim.radiation.read(badge)
    local total_sv = if reading ~= nil and reading.total_sv ~= nil then reading.total_sv else 0.0
    local total_gy = if reading ~= nil and reading.total_gy ~= nil then reading.total_gy else 0.0
    local band = badge_band_for_total(total_sv)
    lines[#lines + 1] = {
        key = "dose_badge_total",
        message = sim.msg(badge_message_key(band), {
            total_sv = format_sv(total_sv),
            total_gy = format_gy(total_gy),
        }),
    }
    return { lines = lines }
end

function instruments.on_alarm_threshold(ev: RadiationThresholdDonePayload): ()
    local alarm = ev.subject
    if not alarm.alive then
        return
    end
    local rec = read_alarm_record(alarm)
    if not rec.armed then
        return
    end
    if ev.threshold == "hazard" and ev.crossed == "above" then
        trigger_alarm_hazard(alarm, ev.at, ev.value)
        return
    end
    local reading = sim.radiation.read(alarm)
    local live_rate = if reading ~= nil then reading.rate_sv_s else ev.value
    local next_level = alarm_level_for_rate(live_rate)
    -- If both `warning` and `hazard` cross upward in the same pass, wait for
    -- the `hazard` crossing so hazard sound and shutter close run once.
    if next_level == "hazard" then
        return
    end
    if rec.level == next_level and alarm.state == next_level then
        return
    end
    rec.level = next_level
    write_alarm_record(alarm, rec)
    if alarm.state ~= next_level then
        sim.appearance.set_state({ entity = alarm, state = next_level })
    end
    local link = sim.link_state(alarm)
    if next_level == "warning" then
        emit_alarm_network(alarm, link, "warning", live_rate)
    else
        emit_alarm_network(alarm, link, "clear", live_rate)
    end
end

function instruments.on_alarm_use(
    ev: InteractionUsePayload
): boolean | { replaced: boolean }
    if ev.gesture ~= "primary" or ev.implement ~= nil then
        return { replaced = false }
    end
    local alarm = ev.subject
    local user = ev.actor
    local rec = read_alarm_record(alarm)
    sim.sound.play({ sound = "click", at = ev.at })
    if rec.armed then
        rec.armed = false
        rec.level = "normal"
        write_alarm_record(alarm, rec)
        if alarm.state ~= "off" then
            sim.appearance.set_state({ entity = alarm, state = "off" })
        end
        send_msg(user, MSG_ALARM_SILENCED, {})
    else
        local reading = sim.radiation.read(alarm)
        local live_rate = if reading ~= nil then reading.rate_sv_s else 0.0
        local next_level = alarm_level_for_rate(live_rate)
        if next_level == "hazard" then
            rec.armed = true
            rec.level = "normal"
            write_alarm_record(alarm, rec)
            trigger_alarm_hazard(alarm, ev.at, live_rate)
        else
            rec.armed = true
            rec.level = next_level
            write_alarm_record(alarm, rec)
            if alarm.state ~= next_level then
                sim.appearance.set_state({ entity = alarm, state = next_level })
            end
        end
        send_msg(user, MSG_ALARM_ARMED, {})
    end
    return true
end

function instruments.on_alarm_examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local alarm = ev.subject
    if alarm == nil or not alarm.alive then
        return { lines = lines }
    end
    local rec = read_alarm_record(alarm)
    if not rec.armed then
        lines[#lines + 1] = {
            key = "radiation_alarm_status",
            message = sim.msg(MSG_ALARM_EXAMINE_OFF, {}),
        }
        return { lines = lines }
    end
    local reading = sim.radiation.read(alarm)
    local rate_sv_s = if reading ~= nil then reading.rate_sv_s else 0.0
    local level = alarm_level_for_rate(rate_sv_s)
    local key = if level == "hazard"
        then MSG_ALARM_EXAMINE_HAZARD
        elseif level == "warning" then MSG_ALARM_EXAMINE_WARNING
        else MSG_ALARM_EXAMINE_NORMAL
    lines[#lines + 1] = {
        key = "radiation_alarm_status",
        message = sim.msg(key, { rate = format_dose_rate(rate_sv_s) }),
    }
    return { lines = lines }
end

-- Define shared entity fields, polling timer, message catalog keys, and
-- round-local ticker cache cleanup once.
function instruments.register_shared(): ()
    if shared_registered then
        return
    end
    shared_registered = true

    for _, key in ZERO_PLACEHOLDER_MESSAGES do
        sim.define("message", key, { placeholders = {} })
    end
    sim.define("message", MSG_GEIGER_OUT_OF_REACH, { placeholders = { "subject" } })
    sim.define("message", MSG_GEIGER_SCAN_CLEAN, { placeholders = { "subject" } })
    sim.define("message", MSG_GEIGER_SCAN_RATE, { placeholders = { "subject", "rate" } })
    sim.define("message", MSG_GEIGER_SCAN_TILE_RATE, { placeholders = { "rate" } })
    sim.define("message", MSG_GEIGER_FILM_CLEAN, { placeholders = { "subject" } })
    sim.define("message", MSG_GEIGER_FILM_DETECTED, {
        placeholders = { "subject", "moles", "substances" },
    })
    sim.define("message", MSG_GEIGER_EXAMINE_ON, { placeholders = { "rate", "clicks" } })
    sim.define("message", MSG_BADGE_READ_IDLE, { placeholders = { "total_sv", "total_gy" } })
    sim.define("message", MSG_BADGE_READ_WARN, { placeholders = { "total_sv", "total_gy" } })
    sim.define("message", MSG_BADGE_READ_EXPOSED, { placeholders = { "total_sv", "total_gy" } })
    sim.define("message", MSG_ALARM_HAZARD_BROADCAST, { placeholders = { "rate" } })
    sim.define(
        "message",
        MSG_ALARM_HAZARD_BROADCAST_IN_AREA,
        { placeholders = { "area", "rate" } }
    )
    sim.define("message", MSG_ALARM_EXAMINE_NORMAL, { placeholders = { "rate" } })
    sim.define("message", MSG_ALARM_EXAMINE_WARNING, { placeholders = { "rate" } })
    sim.define("message", MSG_ALARM_EXAMINE_HAZARD, { placeholders = { "rate" } })

    sim.define("entity_field", instruments.GEIGER_STATE_FIELD, {
        schema = {
            kind = "record",
            fields = {
                on = "bool",
                rate_sv_s = "float",
                rate_hz = "float",
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", instruments.ALARM_STATE_FIELD, {
        schema = {
            kind = "record",
            fields = {
                armed = "bool",
                level = { kind = "enum", values = { "normal", "warning", "hazard" } },
                trips = "int",
            },
        },
        replicate = "server",
    })

    local poll_timer = sim.define("timer", instruments.GEIGER_POLL_TIMER, { scope = "entity" })
    poll_timer:handle("timer.fire", { kind = "react" }, on_geiger_poll)
    sim.handle("entity.despawn.done", { kind = "react" }, on_entity_despawn)
    sim.handle("round.bootstrap", { kind = "react" }, on_round_reset)
    sim.handle("round.end", { kind = "react" }, on_round_reset)
end

-- Bind the wall radiation alarm behavior (called from `content/main.luau`
-- because `content/structures/` files do not run in the script VM).
function instruments.register_alarm(): ()
    if alarm_registered then
        return
    end
    alarm_registered = true
    instruments.register_shared()

    local behavior = sim.define("behavior", "lunatic/tfs:" .. instruments.ALARM_PROTOTYPE, {
        prototype = instruments.ALARM_PROTOTYPE,
    })
    behavior:handle("radiation.threshold.done", { kind = "react" }, instruments.on_alarm_threshold)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, instruments.on_alarm_use)
    behavior:handle("examine.lines", { kind = "transform" }, instruments.on_alarm_examine)
end

-- Convenience entrypoint for `content/main.luau`.
function instruments.register(): ()
    instruments.register_shared()
    instruments.register_alarm()
end

function instruments.attach_geiger(behavior: Definition): ()
    instruments.register_shared()
    behavior:handle("interaction.use", { kind = "replace", route = "self" }, instruments.on_geiger_self_use)
    behavior:handle("interaction.use", { kind = "replace", route = "use" }, instruments.on_geiger_scan_target)
    behavior:handle("attack.swing", { kind = "replace", route = "attack" }, instruments.on_geiger_scan_body)
    behavior:handle("radiation.threshold.done", { kind = "react" }, instruments.on_geiger_threshold)
    behavior:handle("examine.lines", { kind = "transform" }, instruments.on_geiger_examine)
end

function instruments.attach_dose_badge(behavior: Definition): ()
    instruments.register_shared()
    behavior:handle("interaction.use", { kind = "replace", route = "self" }, instruments.on_badge_self_use)
    behavior:handle("radiation.threshold.done", { kind = "react" }, instruments.on_badge_threshold)
    behavior:handle("examine.lines", { kind = "transform" }, instruments.on_badge_examine)
end

function instruments.reset(): ()
    on_round_reset()
end

return instruments
