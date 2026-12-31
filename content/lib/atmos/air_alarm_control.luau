-- An air alarm at work: what it reads, its lamp and voice, its window and lock.
--
-- The lamp, the voice and the window follow the alarm's own reading and need
-- only power. What the network hears is its program's to say
-- (lib/atmos/air_alarm_network.luau).
local area_box = require("@lib/power/area_box")
local areas = require("@lib/areas")
local device_link = require("@lib/device_link")
local firelocks = require("@lib/access/firelock_alarm")
local limits = require("@lib/atmos/air_alarm_limits")
local media_drive = require("@lib/media_drive")
local modes = require("@lib/atmos/air_alarm_modes")
local netmsg = require("@lib/netmsg")
local network = require("@lib/atmos/air_alarm_network")
local panel = require("@lib/atmos/air_alarm_panel")
local pipe_panel = require("@lib/pipe_panel")
local readings = require("@lib/atmos/air_alarm_readings")

local air_alarm_control = {}

export type StatusRecord = {
    mode: modes.AlarmModeId,
    danger: limits.AlertLevel,
    preset: limits.LimitPreset,
    manual_alarm: boolean?,
    emagged: boolean?,
}
export type UseResult = boolean | { replaced: boolean } | { refused: string }

-- One look at the alarm's tile, its link, and its monitored siblings.
type Survey = {
    powered: boolean,
    link: LinkState?,
    reach: network.Reach?,
    fixtures: { network.FixtureAir }?,
    has_firelock: boolean,
    read: MatterRead?, -- the alarm's own tile
    samples: { readings.Sample },
    worst: readings.Judgment,
}
-- The last thing this alarm's program was asked about, and when to ask again.
type Heard = { program: DislProgram?, parent: string?, signature: string, due: number, standing: boolean }

type AlarmFace = "off" | "normal" | "warning" | "hazard"
type AlarmGlow = { read color: string, read range: number, read power: number }

local STATUS_FIELD = "lunatic/tfs:air_alarm_status"
local THRESHOLDS_FIELD = "lunatic/tfs:air_alarm_thresholds"
local SPOKE_FIELD = "lunatic/tfs:air_alarm_spoke"
local WATCH_TAG = "lunatic/tfs:air_alarm_watch"
local WATCH_SWEEP = "lunatic/tfs:air_alarm_sweep"
local BOOT_TIMER = "lunatic/tfs:air_alarm_boot"
local WARN_TIMER = "lunatic/tfs:air_alarm_warn"
local SWEEP_SECONDS = 2
local BOOT_DELAY_SECONDS = 0.1
local VOICE_RADIUS = 7
local VOICE_COOLDOWN_SECONDS = 10 -- AIRALARM_WARNING_COOLDOWN, _air_alarm.dm:1
-- A standing warning is due this much early, which repeats it on the last pass
-- before its five seconds are up: every four.
local REPEAT_SLACK_SECONDS = 1.5
local LOCK_REQUEST = "air_alarm_lock"
local CLICK = "click"
local UI = "lunatic/tfs:ui.air_alarm."
local SAY = "lunatic/tfs:lib.air_alarm."
local NO_CARD_CLASS = "atmos_alarm"
-- The laptop's own window onto a machine (items/electronics/laptop.luau).
local PROGRAMMING_CHANNEL = "programming"

air_alarm_control.STATUS_FIELD = STATUS_FIELD
air_alarm_control.THRESHOLDS_FIELD = THRESHOLDS_FIELD
-- The tick of the last spoken warning.
air_alarm_control.SPOKE_FIELD = SPOKE_FIELD
air_alarm_control.WATCH_TAG = WATCH_TAG
air_alarm_control.WATCH_SWEEP = WATCH_SWEEP
air_alarm_control.BOOT_TIMER = BOOT_TIMER
air_alarm_control.WARN_TIMER = WARN_TIMER
air_alarm_control.SWEEP_SECONDS = SWEEP_SECONDS

local REFUSALS: { [string]: string } = {
    offline = UI .. "offline",
    locked = UI .. "locked",
    emag = UI .. "emag_required",
    unknown = UI .. "invalid_threshold",
    order = UI .. "limits_out_of_order",
}
table.freeze(REFUSALS)
local DENIED = SAY .. "access_denied"
local LOCKED = SAY .. "locked"
local UNLOCKED = SAY .. "unlocked"

-- Tools whose own click this box leaves alone.
local DECLINED_PROTOS: { [string]: boolean } = {
    crowbar = true,
    part_replacer = true,
    laptop = true,
}
table.freeze(DECLINED_PROTOS)

local function glow(color: string): AlarmGlow
    return table.freeze({ color = color, range = 1.5, power = 0.26 })
end

-- The lamp's own light (`_air_alarm.dm:526-537`): teal, yellow or red.
local GLOWS: { [AlarmFace]: AlarmGlow } = {
    normal = glow("#00FFCC"),
    warning = glow("#FFAA00"),
    hazard = glow("#FF0022"),
}
table.freeze(GLOWS)

local PANEL_LIVE: UiLiveFeed = {
    keys = { "parts" },
    linked = { keys = pipe_panel.LINKED_KEYS },
}

-- The native modules a hand's window holds. The files and the program editor
-- are a laptop's alone (items/electronics/laptop.luau), locked or not.
local HAND_MODULES: { string } = table.freeze({ "link" })

-- Both caches may be lost (luau-standards, rule 20): an unknown reader misses
-- one redraw, and an unknown program is asked once more.
local readers: { [string]: boolean } = {}

-- Told of every redraw, for a window this file does not open.
export type WindowWatcher = (
    alarm: Handle,
    view: { [string]: any },
    acts: { [string]: number }
) -> ()
local watcher: WindowWatcher? = nil
local heard: { [string]: Heard } = {}

local function read_status(alarm: Handle): (StatusRecord, boolean)
    local raw = sim.field.get(alarm, STATUS_FIELD)
    if type(raw) ~= "table" then
        return { mode = "filtering", danger = "none", preset = "standard" }, false
    end
    -- The field is this file's own, and its schema holds the words to a string.
    return table.clone(raw) :: StatusRecord, true
end

local function write_status(alarm: Handle, status: StatusRecord): ()
    sim.field.set({ entity = alarm, key = STATUS_FIELD, value = status })
end

local function read_overrides(alarm: Handle): limits.LimitOverrides
    return limits.from_entries(sim.field.get(alarm, THRESHOLDS_FIELD))
end

local function write_overrides(alarm: Handle, overrides: limits.LimitOverrides): ()
    local entries = limits.to_entries(overrides)
    if #entries == 0 then
        sim.field.clear({ entity = alarm, key = THRESHOLDS_FIELD })
    else
        sim.field.set({ entity = alarm, key = THRESHOLDS_FIELD, value = entries })
    end
end

local function sync_light(alarm: Handle, face: AlarmFace): ()
    local want: AlarmGlow? = GLOWS[face]
    local now = sim.light.read(alarm)
    if want == nil then
        if now ~= nil and now.enabled then
            sim.light.set({ entity = alarm, enabled = false })
        end
    elseif
        now == nil
        or not now.enabled
        or now.color ~= want.color
        or math.abs(now.range - want.range) > 1e-4
        or math.abs(now.power - want.power) > 1e-4
    then
        sim.light.set({
            entity = alarm,
            enabled = true,
            color = want.color,
            range = want.range,
            power = want.power,
        })
    end
end

local function sync_appearance(alarm: Handle, powered: boolean, danger: limits.AlertLevel): ()
    local face: AlarmFace = if not powered
        then "off"
        elseif danger == "none" then "normal"
        else danger
    if alarm.state ~= face then
        sim.appearance.set_state({ entity = alarm, state = face })
    end
    sync_light(alarm, face)
end

-- Reads the alarm's own tile and its online monitored siblings.
local function survey(
    alarm: Handle,
    set: limits.LimitSet,
    reach: network.Reach?,
    previous: Survey?,
    link: LinkState?
): Survey
    local out: Survey = {
        powered = sim.is_powered(alarm),
        link = nil,
        reach = nil,
        fixtures = nil,
        has_firelock = false,
        read = nil,
        samples = {},
        worst = readings.calm(),
    }
    if not out.powered then
        return out
    end
    local function add(entity: Handle, mac: string, class: string, read: MatterRead): ()
        local judgment = readings.judge(set, read)
        readings.merge(out.worst, judgment)
        out.samples[#out.samples + 1] = {
            entity = entity,
            mac = mac,
            class = class,
            pressure_kpa = read.pressure_kpa,
            temp_k = read.temp_k,
            judgment = judgment,
        }
    end
    local tile = alarm.tile
    local own = if tile ~= nil then sim.matter_read(tile.matter) else nil
    out.read = own
    if own ~= nil then
        add(
            alarm,
            if link ~= nil then link.mac else "",
            if link ~= nil then link.class or NO_CARD_CLASS else NO_CARD_CLASS,
            own
        )
    end
    if link ~= nil and not link.suspended then
        out.link = link
        if link.parent ~= nil then
            local fixtures: { network.FixtureAir }
            local previous_link = if previous ~= nil then previous.link else nil
            local previous_reach = if previous ~= nil then previous.reach else nil
            local previous_fixtures = if previous ~= nil then previous.fixtures else nil
            -- The cap and membership check prove this same-parent route is
            -- complete. Reuse it for fixtures and this alarm's firelock queue.
            if
                previous ~= nil
                and previous.powered
                and previous_link ~= nil
                and previous_link.state == "online"
                and previous_link.role == "endpoint"
                and link.state == "online"
                and link.role == "endpoint"
                and previous_link.parent == link.parent
                and previous_reach ~= nil
                and #previous_reach < 256
                and previous_fixtures ~= nil
                and table.find(previous_reach, alarm) ~= nil
            then
                fixtures = previous_fixtures
                out.reach = previous_reach
                out.has_firelock = previous.has_firelock
            else
                out.reach = reach or sim.query.link_reach(alarm)
                fixtures, out.has_firelock = network.air_beside(alarm, link, out.reach)
            end
            out.fixtures = fixtures
            for _, air in fixtures do
                add(air.entity, air.mac, air.class, air.read)
            end
        end
    end
    return out
end

-- Schedules the spoken warning, once in ten seconds. A sweep stands nowhere, so
-- the line itself goes out from a timer on the alarm.
local function speak(alarm: Handle, worst: readings.Judgment): ()
    local key = readings.warning_key(worst)
    if key == nil then
        return
    end
    local now = sim.tick()
    local last = sim.field.get(alarm, SPOKE_FIELD)
    if type(last) == "number" and now - last < sim.ticks(VOICE_COOLDOWN_SECONDS) then
        return
    end
    local refused = sim.timer.schedule({
        id = WARN_TIMER,
        scope = alarm,
        delay_seconds = sim.seconds(1),
        payload = key,
    })
    if refused == nil then
        sim.field.set({ entity = alarm, key = SPOKE_FIELD, value = now })
    end
end

-- Asks the program when the alarm or the program has just started, when what
-- stands changed, and every five seconds while something stands. Only the sweep
-- calls it, so an address sends at most one round of messages a pass.
local function tell(
    alarm: Handle,
    now: Survey,
    status: StatusRecord,
    set: limits.LimitSet
): ()
    local key = tostring(alarm)
    if now.link == nil then
        heard[key] = nil
        network.forget(alarm)
        return
    end
    -- Recheck even on a quiet sweep, e.g. a firelock has just regained power.
    if now.has_firelock then
        firelocks.queue(now.link, now.reach)
    end
    local manual = status.manual_alarm == true
    local program = sim.disl.slot_program(alarm, network.PROGRAM_SLOT)
    local signature = readings.signature(now.samples, manual)
    local last, tick = heard[key], sim.tick()
    local kind: network.AskReason = if last == nil or last.program ~= program or last.parent ~= now.link.parent
        then "boot"
        elseif last.signature ~= signature then "reading"
        else "repeat"
    if kind == "repeat" and last ~= nil and not (last.standing and tick >= last.due) then
        return
    end
    local asked, said = network.tell(alarm, now.link, {
        kind = kind,
        manual = manual,
        samples = now.samples,
        limits = readings.guest_limits(set),
    }, now.worst.causes)
    if asked then
        heard[key] = {
            program = program,
            parent = now.link.parent,
            signature = signature,
            due = tick + sim.ticks(netmsg.WARNING_REPEAT_SECONDS - REPEAT_SLACK_SECONDS),
            standing = said or next(now.worst.causes) ~= nil,
        }
    else
        firelocks.pending(alarm, now.link.parent)
    end
end

local function facts_of(
    alarm: Handle,
    status: StatusRecord,
    overrides: limits.LimitOverrides,
    set: limits.LimitSet,
    now: Survey
): panel.PanelFacts
    return {
        locked = device_link.locked(alarm, now.link),
        online = now.link ~= nil,
        mode = status.mode,
        danger = status.danger,
        preset = status.preset,
        manual_alarm = status.manual_alarm == true,
        emagged = status.emagged == true,
        program_faulted = network.faulted(alarm),
        area = areas.name(alarm),
        overrides = overrides,
        detail = if now.read ~= nil then readings.detail(set, overrides, now.read) else nil,
        samples = now.samples,
    }
end

-- Redraws every open window. It names no native module, so each keeps what it
-- was opened with.
local function refresh(alarm: Handle, facts: panel.PanelFacts): ()
    local view, acts = panel.build(facts)
    ui.update_all({
        owner = alarm,
        view = view,
        actions = acts,
    })
    if watcher ~= nil then
        watcher(alarm, view, acts)
    end
end

-- Alarms on one hub share its fixtures, so every one of them shows the mode the
-- fixtures were last put in: one left on Cycle would undo another's press.
local function share_mode(
    peers: { Handle },
    mode: modes.AlarmModeId
): ()
    for _, peer in peers do
        local theirs = read_status(peer)
        if theirs.mode ~= mode then
            theirs.mode = mode
            write_status(peer, theirs)
        end
    end
end

-- Settles `status` on what `now` shows: Cycle turns to Filtering once the room
-- is empty (tg `air_alarm_modes.dm:129-143`), and the lamp follows. This one
-- step is the host's and not the program's, so that no edit can leave a room
-- pumped to vacuum.
local function settle(alarm: Handle, status: StatusRecord, now: Survey, dirty: boolean): ()
    local mode, danger = status.mode, status.danger
    if not now.powered then
        if dirty then
            write_status(alarm, status)
        end
        sync_appearance(alarm, false, danger)
        return
    end
    local link, own = now.link, now.read
    if link ~= nil and own ~= nil and modes.should_cycle_replace(mode, own.pressure_kpa) then
        status.mode = "filtering"
        local _, peers = network.drive(alarm, link, "filtering", now.reach)
        share_mode(peers, "filtering")
    end
    status.danger = if status.manual_alarm then "hazard" else readings.danger(now.worst.causes)
    if dirty or status.mode ~= mode or status.danger ~= danger then
        write_status(alarm, status)
    end
    sync_appearance(alarm, true, status.danger)
end

-- One alarm's whole pass. `aloud` also lets it speak and ask its program.
local function pass(alarm: Handle, aloud: boolean, previous: Survey?): Survey
    local status, existed = read_status(alarm)
    local overrides = read_overrides(alarm)
    local set = limits.set_of(overrides, status.preset)
    local now = survey(alarm, set, nil, previous, sim.link_state(alarm))
    settle(alarm, status, now, not existed)
    if aloud then
        if now.powered then
            speak(alarm, now.worst)
        end
        tell(alarm, now, status, set)
    end
    if readers[tostring(alarm)] then
        refresh(alarm, facts_of(alarm, status, overrides, set, now))
    end
    return now
end

-- A fresh look at `alarm` for a window about to open on it.
local function look(alarm: Handle): (panel.PanelFacts, boolean)
    local status, existed = read_status(alarm)
    local overrides = read_overrides(alarm)
    local set = limits.set_of(overrides, status.preset)
    local link = sim.link_state(alarm)
    local now = survey(alarm, set, nil, nil, link)
    settle(alarm, status, now, not existed)
    return facts_of(alarm, status, overrides, set, now), link ~= nil
end

-- What another file's window on `alarm` shows and may do. The caller checks the
-- lock before it opens one, and hears each later redraw through `watch`.
function air_alarm_control.window(alarm: Handle): ({ [string]: any }, { [string]: number })
    local facts = look(alarm)
    local view, acts = panel.build(facts)
    readers[tostring(alarm)] = true
    return view, acts
end

-- Names the one listener, the laptop's page (items/electronics/laptop.luau).
function air_alarm_control.watch(listener: WindowWatcher): ()
    watcher = listener
end

-- Opens the window. Shut, it shows this box's readings and nothing of the
-- fixtures beside it: nothing but this check keeps their controls from a
-- viewer (the engine's docs/pack-ui/linked-devices.md).
local function open_panel(ev: InteractionUsePayload): boolean
    local held = ev.implement
    if
        ev.gesture ~= "primary"
        or (held ~= nil and held.prototype ~= nil and DECLINED_PROTOS[held.prototype])
    then
        return false
    end
    local alarm = ev.subject
    local facts, link_present = look(alarm)
    local view, acts = panel.build(facts)
    ui.open({
        viewer = ev.actor,
        owner = alarm,
        view = view,
        actions = acts,
        live = if facts.locked then nil else PANEL_LIVE,
        include_native = if facts.locked then nil else HAND_MODULES,
    })
    readers[tostring(alarm)] = true
    if held == nil and not link_present then
        sim.message.send({
            recipient = ev.actor,
            message = sim.msg("lunatic/tfs:lib.device_link.no_card", {}),
        })
    end
    return true
end

-- Throws the lock, tg's right-click on the box (`air_alarm_interact.dm:61-80`). Only
-- whoever its key admits may open it; shutting it asks nothing.
local function toggle_lock(ev: InteractionUsePayload): UseResult
    local alarm = ev.subject
    local shut = device_link.locked(alarm)
    if shut then
        local key = sim.field.get(alarm, area_box.LOCK_KEY)
        if
            type(key) == "string"
            and key ~= ""
            and not sim.access.check({ actor = ev.actor, requires = key }).allowed
        then
            return { refused = DENIED }
        end
    end
    sim.latch.set({
        subject = alarm,
        latch = device_link.LOCK,
        on = not shut,
        request_id = LOCK_REQUEST,
    })
    sim.sound.play({ sound = CLICK, at = ev.at })
    sim.message.send({
        recipient = ev.actor,
        message = sim.msg(if shut then UNLOCKED else LOCKED, {}),
    })
    return true
end

-- `interaction.use`: the lock, a disk for its drive, then its window.
function air_alarm_control.use(ev: InteractionUsePayload): UseResult
    if ev.gesture == "secondary" then
        return toggle_lock(ev)
    elseif
        (ev.implement ~= nil and media_drive.insert(ev, device_link.locked(ev.subject)))
        or open_panel(ev)
    then
        return true
    end
    return { replaced = false }
end

-- `latch.changed`: a window opened under the other state of the lock shows too
-- much or too little, so every one shuts, a laptop's included.
function air_alarm_control.on_latch(ev: LatchChangedPayload): ()
    if ev.latch ~= device_link.LOCK then
        return
    end
    local alarm = ev.subject
    ui.close_all({ owner = alarm })
    ui.close_all({ owner = alarm, channel = PROGRAMMING_CHANNEL })
    readers[tostring(alarm)] = nil
end

local function refuse(actor: Handle, key: string): boolean
    local mind = actor.mind
    if mind ~= nil then
        sim.message.notify({ audience = mind, message = sim.msg(key, {}) })
    end
    return true
end

-- Puts the room's fixtures in `mode`. The last press on a hub wins.
local function set_mode(
    alarm: Handle,
    status: StatusRecord,
    link: LinkState,
    mode: modes.AlarmModeId
): network.Reach?
    status.mode = mode
    local reach: network.Reach? = if link.parent ~= nil
        then sim.query.link_reach(alarm)
        else nil
    local driven, peers = network.drive(alarm, link, mode, reach)
    share_mode(peers, mode)
    sim.ledger.record({
        kind = "lunatic/tfs:air_alarm_mode",
        fields = { alarm = alarm, mode = mode, members = driven, area = areas.name(alarm) },
    })
    return reach
end

local function update_control(
    alarm: Handle,
    status: StatusRecord,
    action: string,
    link: LinkState?
): (boolean, network.Reach?, string?)
    local mode = modes.MODE_BY_ACTION[action]
    if mode ~= nil then
        if link == nil or link.suspended then
            return false, nil, REFUSALS.offline
        elseif mode.emag and status.emagged ~= true then
            return false, nil, REFUSALS.emag
        end
        return true, set_mode(alarm, status, link, mode.id), nil
    elseif action == "alarm_trigger" then
        status.manual_alarm = true
    elseif action == "alarm_reset" then
        status.manual_alarm = nil
    else
        return false, nil, nil
    end
    return true, nil, nil
end

local function finish_control(
    alarm: Handle,
    status: StatusRecord,
    overrides: limits.LimitOverrides,
    reach: network.Reach?
): ()
    local set = limits.set_of(overrides, status.preset)
    local now = survey(alarm, set, reach, nil, sim.link_state(alarm))
    settle(alarm, status, now, true)
    refresh(alarm, facts_of(alarm, status, overrides, set, now))
end

local function live_station_ai(actor: Handle): boolean
    if not actor.alive then
        return false
    end
    local mind = actor.mind
    if mind == nil or not mind.animate then
        return false
    end
    local body = sim.body.read(actor)
    return body ~= nil
        and body.plan == "station_ai"
        and body.viable
        and body.animate
        and table.find(body.thresholds, "crit") == nil
end

local function edit_limits(
    alarm: Handle,
    overrides: limits.LimitOverrides,
    edit: limits.LimitEdit?,
    preset: limits.LimitPreset
): (limits.LimitOverrides?, string?)
    if edit == nil then
        return nil, REFUSALS.unknown
    end
    local changed, why = limits.apply(overrides, edit, preset)
    if changed == nil then
        return nil, REFUSALS[why or "unknown"]
    end
    write_overrides(alarm, changed)
    sim.ledger.record({
        kind = "lunatic/tfs:air_alarm_threshold",
        fields = {
            alarm = alarm,
            area = areas.name(alarm),
            metric = edit.metric,
            bound = edit.bound,
            value = if edit.kind == "set" then edit.value else nil,
            reset = if edit.kind == "reset" then true else nil,
        },
    })
    return changed, nil
end

-- `interaction.act`, from the window or a laptop's. The lock is read again for
-- every act: a window may outlive the moment it was opened in.
function air_alarm_control.act(ev: InteractionActPayload): any
    local action = ev.action
    local mode = modes.MODE_BY_ACTION[action]
    local preset = limits.PRESET_BY_ACTION[action]
    local remote = pipe_panel.REMOTE_ACTIONS[action] ~= nil
    if
        not remote
        and mode == nil
        and preset == nil
        and action ~= "alarm_trigger"
        and action ~= "alarm_reset"
        and action ~= "set_threshold"
        and action ~= "reset_threshold"
    then
        return { replaced = false }
    end

    local alarm = ev.subject
    if not sim.is_powered(alarm) then
        return refuse(ev.actor, REFUSALS.offline)
    elseif device_link.locked(alarm) then
        return refuse(ev.actor, REFUSALS.locked)
    elseif remote then
        return pipe_panel.remote_act(ev)
    end

    local status = read_status(alarm)
    local overrides = read_overrides(alarm)
    local reach: network.Reach? = nil
    if mode ~= nil or action == "alarm_trigger" or action == "alarm_reset" then
        local link = if mode ~= nil then sim.link_state(alarm) else nil
        local applied, control_reach, why = update_control(alarm, status, action, link)
        if not applied then
            return if why ~= nil then refuse(ev.actor, why) else { replaced = false }
        end
        reach = control_reach
    elseif preset ~= nil then
        status.preset = preset
        overrides = {}
        write_overrides(alarm, overrides)
        sim.ledger.record({
            kind = "lunatic/tfs:air_alarm_threshold",
            fields = { alarm = alarm, area = areas.name(alarm), preset = preset },
        })
    else
        local raw = ev.value or ""
        local edit = if action == "set_threshold"
            then limits.parse_set(raw)
            else limits.parse_reset(raw)
        local changed, why = edit_limits(alarm, overrides, edit, status.preset)
        if changed == nil then
            return refuse(ev.actor, why or REFUSALS.unknown)
        end
        overrides = changed
    end

    sim.sound.play({ sound = CLICK, at = ev.at })
    finish_control(alarm, status, overrides, reach)
    return true
end

-- The station AI console validates the current AI role and selected device.
-- This boundary still checks the live body and only exposes alarm controls.
function air_alarm_control.station_order(actor: Handle, alarm: Handle, action: string): boolean
    if not live_station_ai(actor) or not alarm.alive or alarm.prototype ~= network.PROTOTYPE then
        return false
    end
    local link = sim.link_state(alarm)
    if
        link == nil
        or link.state ~= "online"
        or link.suspended
        or not sim.is_powered(alarm)
    then
        return false
    end
    if alarm.tile == nil then
        return false
    end

    local status = read_status(alarm)
    if
        (action == "alarm_trigger" and status.manual_alarm == true)
        or (action == "alarm_reset" and status.manual_alarm ~= true)
    then
        return false
    end
    local overrides = read_overrides(alarm)
    local applied, reach = update_control(alarm, status, action, link)
    if not applied then
        return false
    end
    finish_control(alarm, status, overrides, reach)
    return true
end

function air_alarm_control.on_initialize(ev: EntityInitializeDonePayload): ()
    local alarm = ev.entity
    sim.tag.add({ entity = alarm, tag = WATCH_TAG })
    pass(alarm, false, nil)
    sim.timer.schedule({
        id = BOOT_TIMER,
        scope = alarm,
        delay_seconds = BOOT_DELAY_SECONDS,
        payload = nil,
    })
end

function air_alarm_control.on_boot_timer(ev: TimerFirePayload): ()
    local alarm = ev.scope_entity
    if alarm ~= nil and alarm.alive then
        pass(alarm, false, nil)
    end
end

function air_alarm_control.on_warn_timer(ev: TimerFirePayload): ()
    local alarm, key = ev.scope_entity, ev.payload
    if alarm == nil or not alarm.alive or type(key) ~= "string" or not sim.is_powered(alarm) then
        return
    end
    local tile = alarm.tile
    if tile ~= nil then
        local room = areas.name(tile)
        local message = if room ~= nil
            then sim.msg(key .. "_in_area", { area = room })
            else sim.msg(key, {})
        sim.message.broadcast({ at = tile, radius = VOICE_RADIUS, message = message })
    end
end

-- `sweep.page`: at most two alarms; its optional fixture snapshot ends here.
function air_alarm_control.on_sweep_page(ev: SweepPagePayload): ()
    local previous: Survey? = nil
    for _, alarm in ev.entities do
        if alarm.alive then
            previous = pass(alarm, true, previous)
        else
            previous = nil
        end
    end
end

-- `link.emit.done`: a message that reached nobody is said again on the next
-- pass. An alarm on the air has its own hub to hear it, so nobody means that the
-- tick's deliveries were spent (the engine's docs/devices/api.md), which the
-- completion still calls done.
function air_alarm_control.on_emit_done(ev: LinkEmitDonePayload): ()
    local last = heard[tostring(ev.self)]
    if last == nil or (ev.result == "done" and ev.recipients > 0) then
        return
    end
    network.unsent(ev.self, ev.token)
    last.due, last.standing = 0, true
end

function air_alarm_control.on_round_reset(): ()
    table.clear(readers)
    table.clear(heard)
end

function air_alarm_control.message_keys(): { string }
    local keys: { string } = { DENIED, LOCKED, UNLOCKED }
    for _, key in REFUSALS do
        keys[#keys + 1] = key
    end
    for _, key in readings.WARNING_KEYS do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

function air_alarm_control.area_message_keys(): { string }
    local keys: { string } = {}
    for _, key in readings.WARNING_KEYS do
        keys[#keys + 1] = key .. "_in_area"
    end
    table.sort(keys)
    return keys
end

return air_alarm_control
