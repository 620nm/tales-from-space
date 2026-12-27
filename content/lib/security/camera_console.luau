-- Security camera console (embedded system, up to 9 simultaneous panes) and
-- downloadable `camera_monitor.app` laptop client (strictly single-camera,
-- `max_panes = 1`). Per-pane switches (`color`, `sound`, `visible_chat`,
-- `inspect`, `context_menu`) update live via `sim.camera.move`.

local actor_context = require("@lib/closets/actor_context")
local camera_console_view = require("@lib/security/camera_console_view")
local camera_network = require("@lib/security/camera_network")
local connected_clients = require("@lib/connected_clients")
local device_networking = require("@lib/device_networking")
local embedded_system = require("@lib/embedded_system")
local laptop_apps = require("@lib/laptop_apps")

local camera_console = {}

type PaneState = camera_console_view.PaneState
type ReaderSession = camera_console_view.ReaderSession
type SwitchName = camera_console_view.SwitchName
type Watch = camera_console_view.Watch

local CHANNEL = "security_cameras"
local REMOTE_CHANNEL = "app.camera_monitor"
local PRESENTATION = "security/cameras"
local UI_UPDATE_TOKEN = "camera_console_ui"
local FEED_TOKEN = "camera_console_feed"
local EMBEDDED_MAX_PANES = 9
local REMOTE_MAX_PANES = 1
local REFRESH_SECONDS = 2
local MAX_HISTORY = 32

camera_console.PROTOTYPE = "security_camera_console"
camera_console.CHANNEL = CHANNEL
camera_console.REMOTE_CHANNEL = REMOTE_CHANNEL
camera_console.APP_ID = "camera_monitor"
camera_console.WATCH_TAG = "lunatic/tfs:camera_console_watched"
camera_console.REFRESH_SWEEP = "lunatic/tfs:camera_console_refresh"
camera_console.REFRESH_SECONDS = REFRESH_SECONDS
camera_console.EMBEDDED_MAX_PANES = EMBEDDED_MAX_PANES
camera_console.REMOTE_MAX_PANES = REMOTE_MAX_PANES

local MESSAGE_PREFIX = "lunatic/tfs:lib.camera_console."
local MSG_UNAVAILABLE = MESSAGE_PREFIX .. "camera_unavailable"
local MSG_PANE_LIMIT = MESSAGE_PREFIX .. "pane_limit"
local MSG_NO_POWER = MESSAGE_PREFIX .. "no_power"
local MSG_DISCONNECTED = MESSAGE_PREFIX .. "disconnected"

local ACTIONS: { [string]: number } = {
    select_camera = 64,
    toggle_switch = 32,
    add_pane = 0,
    remove_pane = 16,
    set_panes = 8,
    disconnect_client = 32,
    network_auto_discover = device_networking.ACTIONS.network_auto_discover,
    network_join = device_networking.ACTIONS.network_join,
    network_disconnect = device_networking.ACTIONS.network_disconnect,
}
table.freeze(ACTIONS)

local watches: { [string]: Watch } = {}
local spawned_consoles: { [string]: Handle } = {}
local next_console_seq = 0
local next_reader_gen = 0

function camera_console.message_keys(): { string }
    return {
        MSG_UNAVAILABLE,
        MSG_PANE_LIMIT,
        MSG_NO_POWER,
        MSG_DISCONNECTED,
    }
end

function camera_console.reset(): ()
    table.clear(watches)
    table.clear(spawned_consoles)
    next_console_seq = 0
    next_reader_gen = 0
end

-- Validate a `set_panes` count string (`"1"`..`tostring(max_panes)`) for an
-- embedded console (`max_panes > 1`). Returns nil on any invalid or refused input.
function camera_console.parse_set_panes(
    raw: unknown,
    source_mode: camera_console_view.SourceMode,
    max_panes: number
): number?
    if source_mode ~= "embedded" or max_panes <= 1 then
        return nil
    end
    if type(raw) ~= "string" or string.match(raw, "^%d+$") == nil then
        return nil
    end
    local count = tonumber(raw)
    if count == nil or count < 1 or count > max_panes then
        return nil
    end
    return count
end

local function is_remote_device(device: Handle): boolean
    return (device.base or device.prototype) == "laptop"
end

local function notify(actor: Handle?, key: string): ()
    if actor ~= nil and actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    end
end

-- The console itself signs nobody in, so its rows and its client name no one
-- (connected_clients.luau does the same for every other device).
local function append_history(
    watch: Watch,
    actor: Handle?,
    action: string,
    detail: string?
): ()
    local actor_kind: connected_clients.ActorKind = if watch.source_mode == "embedded"
        then "root"
        elseif connected_clients.actor_is_silicon(actor) then "silicon"
        else "user"
    local entry: connected_clients.HistoryEntry = {
        tick = sim.tick(),
        actor_kind = actor_kind,
        actor_name = if actor_kind ~= "root"
            then connected_clients.resolve_actor_name(actor, watch.console)
            else nil,
        action = action,
        detail = detail,
    }
    watch.history[#watch.history + 1] = entry
    if #watch.history > MAX_HISTORY then
        table.remove(watch.history, 1)
    end
end

local function slot(console: Handle): Watch
    local key = tostring(console)
    local current = watches[key]
    if current == nil then
        next_console_seq += 1
        local remote = is_remote_device(console)
        local created: Watch = {
            console = console,
            console_seq = next_console_seq,
            source_mode = if remote then "remote_app" else "embedded",
            channel = if remote then REMOTE_CHANNEL else CHANNEL,
            max_panes = if remote then REMOTE_MAX_PANES else EMBEDDED_MAX_PANES,
            allow_fullscreen = not remote,
            readers = {},
            history = {},
            clients = {},
        }
        watches[key] = created
        return created
    end
    return current
end

local function sorted_watch_keys(): { string }
    local keys: { string } = {}
    for key in watches do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local function sorted_console_keys(): { string }
    local keys: { string } = {}
    for key in spawned_consoles do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local function sorted_reader_keys(watch: Watch): { string }
    local keys: { string } = {}
    for key in watch.readers do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local function has_readers(watch: Watch): boolean
    for _ in watch.readers do
        return true
    end
    return false
end

local function close_pane_feed(session: ReaderSession, pane: PaneState): ()
    if pane.camera ~= nil then
        local old_camera = pane.camera
        pane.camera = nil
        camera_network.remove_watcher(old_camera)
    end
    pane.mac = nil
    pane.label = nil
    if session.participant ~= nil then
        sim.camera.close({
            participant = session.participant,
            key = pane.key,
        })
    end
end

local function close_session_feeds(session: ReaderSession): ()
    for _, pane in session.panes do
        close_pane_feed(session, pane)
    end
end

local function drop_reader(watch: Watch, reader_key: string): ()
    local session = watch.readers[reader_key]
    if session == nil then
        return
    end
    watch.readers[reader_key] = nil
    watch.clients[reader_key] = nil
    close_session_feeds(session)
end

local function drop_watch_if_empty(console: Handle, key: string): ()
    local current = watches[key]
    if current == nil or has_readers(current) then
        return
    end
    watches[key] = nil
    if console.alive then
        sim.tag.remove({ entity = console, tag = camera_console.WATCH_TAG })
    end
end

local function reader_in_reach(watch: Watch, reader: Handle): boolean
    if not reader.alive then
        return false
    end
    if watch.source_mode == "remote_app" then
        if watch.console.state ~= "on" then
            return false
        end
        if sim.custody.holder(watch.console) == reader then
            return true
        end
    elseif not sim.is_powered(watch.console) then
        return false
    end
    return actor_context.adjacent(reader, watch.console)
end

local function record_client_session(watch: Watch, reader_key: string, reader: Handle): ()
    local link = sim.link_state(watch.console)
    local mac = if link ~= nil then link.mac else ""
    local kind: connected_clients.ClientKind = if watch.source_mode == "embedded"
        then "embedded"
        elseif connected_clients.actor_is_silicon(reader) then "silicon"
        else "laptop"
    watch.clients[reader_key] = {
        mac = mac,
        name = watch.console.name or watch.source_mode,
        kind = kind,
        user_name = if kind ~= "embedded"
            then connected_clients.resolve_actor_name(reader, watch.console)
            else nil,
        connected_tick = sim.tick(),
    }
end

local function ensure_session(console: Handle, reader: Handle): (Watch, ReaderSession, string)
    local watch = slot(console)
    if watch.source_mode == "embedded" then
        spawned_consoles[tostring(console)] = console
    end
    local reader_key = tostring(reader)
    local session = watch.readers[reader_key]
    local mind = reader.mind
    local participant = if mind ~= nil then mind.player else nil
    if session == nil then
        next_reader_gen += 1
        session = {
            viewer = reader,
            participant = participant,
            gen = next_reader_gen,
            next_pane_id = 0,
            panes = {},
        }
        session.panes[1] = camera_console_view.new_pane(watch, session)
        watch.readers[reader_key] = session
        record_client_session(watch, reader_key, reader)
        sim.tag.add({ entity = console, tag = camera_console.WATCH_TAG })
    else
        session.viewer = reader
        session.participant = participant
    end
    return watch, session, reader_key
end

local function find_pane(session: ReaderSession, pane_id: number): (PaneState?, number?)
    for i = 1, #session.panes do
        local pane = session.panes[i]
        if pane.pane_id == pane_id then
            return pane, i
        end
    end
    return nil, nil
end

local function prune_stale_panes(
    watch: Watch,
    session: ReaderSession,
    available: { camera_network.CameraEntry }
): ()
    local by_mac: { [string]: camera_network.CameraEntry } = {}
    for _, entry in available do
        by_mac[entry.mac] = entry
    end
    for _, pane in session.panes do
        if pane.mac ~= nil then
            local entry = by_mac[pane.mac]
            if entry == nil or not camera_network.is_feed_live(entry.entity) then
                close_pane_feed(session, pane)
            else
                pane.label = entry.name
            end
        end
    end
end

local function prune(watch: Watch, close_unauthorized: boolean): boolean
    local any = false
    for _, key in sorted_reader_keys(watch) do
        local session = watch.readers[key]
        if session == nil then
            continue
        end
        local reader = session.viewer
        if not reader.alive then
            drop_reader(watch, key)
        elseif watch.source_mode == "remote_app" then
            local allowed =
                embedded_system.check_remote_channel(watch.console, reader, REMOTE_CHANNEL)
            if not allowed then
                drop_reader(watch, key)
                if close_unauthorized and watch.console.alive then
                    ui.close_all({
                        owner = watch.console,
                        viewer = reader,
                        channel = REMOTE_CHANNEL,
                    })
                end
            elseif reader_in_reach(watch, reader) then
                any = true
            else
                drop_reader(watch, key)
            end
        elseif reader_in_reach(watch, reader) then
            any = true
        else
            drop_reader(watch, key)
            -- The engine shuts a window out of reach, never one on a dark machine.
            if close_unauthorized and not sim.is_powered(watch.console) then
                ui.close_all({ owner = watch.console, viewer = reader, channel = watch.channel })
            end
        end
    end
    return any
end

-- The laptop sessions a console answers for: those standing in its own device tree.
local function remote_watches(console: Handle): { Watch }
    local found: { Watch } = {}
    for _, member in sim.query.link_tree(console) do
        local watch = watches[tostring(member)]
        if watch ~= nil and watch.source_mode == "remote_app" then
            found[#found + 1] = watch
        end
    end
    return found
end

local function remote_client_rows(console: Handle): { connected_clients.ClientRecord }
    local rows: { connected_clients.ClientRecord } = {}
    for _, watch in remote_watches(console) do
        for _, client in watch.clients do
            rows[#rows + 1] = client
        end
    end
    return rows
end

local function push_refresh(console: Handle): ()
    local key = tostring(console)
    local watch = watches[key]
    if watch == nil or not console.alive then
        return
    end
    prune(watch, true)
    local available = camera_network.discover_cameras(console)
    local remote_rows = if watch.source_mode == "embedded" then remote_client_rows(console) else nil
    for _, reader_key in sorted_reader_keys(watch) do
        local session = watch.readers[reader_key]
        if session == nil then
            continue
        end
        prune_stale_panes(watch, session, available)
        local refused = ui.update({
            viewer = session.viewer,
            owner = console,
            channel = watch.channel,
            view = camera_console_view.view(console, watch, session, available, remote_rows),
            actions = ACTIONS,
            token = {
                kind = UI_UPDATE_TOKEN,
                console = key,
                reader = reader_key,
                gen = session.gen,
            },
        })
        if refused ~= nil then
            drop_reader(watch, reader_key)
        end
    end
    drop_watch_if_empty(console, key)
end

local function feed_token(
    watch: Watch,
    session: ReaderSession,
    pane: PaneState,
    reopened: boolean
): { [string]: unknown }
    return {
        kind = FEED_TOKEN,
        console = tostring(watch.console),
        reader = tostring(session.viewer),
        gen = session.gen,
        pane = pane.pane_id,
        reopened = reopened,
    }
end

-- Put `pane`'s switches on the feed it already has. A feed the engine closed
-- by itself answers `unknown_camera` to `on_feed_done`.
local function apply_pane_switches(
    watch: Watch,
    session: ReaderSession,
    pane: PaneState,
    reopened: boolean
): CameraRefusal?
    if pane.camera == nil or session.participant == nil then
        return nil
    end
    return sim.camera.move({
        participant = session.participant,
        key = pane.key,
        target = pane.camera,
        label = pane.label,
        color = pane.color,
        sound = pane.sound,
        visible_chat = pane.visible_chat,
        inspect = pane.inspect,
        context_menu = pane.context_menu,
        token = feed_token(watch, session, pane, reopened),
    })
end

local function open_or_move_pane(
    watch: Watch,
    session: ReaderSession,
    pane: PaneState,
    entry: camera_network.CameraEntry
): boolean
    local participant = session.participant
    if participant == nil then
        return false
    end
    local prev_camera = pane.camera
    if prev_camera == nil then
        local refusal = sim.camera.open({
            participant = participant,
            key = pane.key,
            target = entry.entity,
            label = entry.name,
            custody_anchor = watch.console,
            custody_channel = watch.channel,
            color = pane.color,
            sound = pane.sound,
            visible_chat = pane.visible_chat,
            inspect = pane.inspect,
            context_menu = pane.context_menu,
            token = feed_token(watch, session, pane, false),
        })
        if refusal ~= nil then
            return false
        end
        pane.mac = entry.mac
        pane.label = entry.name
        pane.camera = entry.entity
        camera_network.add_watcher(entry.entity)
        return true
    end
    local refusal = sim.camera.move({
        participant = participant,
        key = pane.key,
        target = entry.entity,
        label = entry.name,
        color = pane.color,
        sound = pane.sound,
        visible_chat = pane.visible_chat,
        inspect = pane.inspect,
        context_menu = pane.context_menu,
        token = feed_token(watch, session, pane, false),
    })
    if refusal ~= nil then
        close_pane_feed(session, pane)
        return false
    end
    if prev_camera ~= entry.entity then
        camera_network.remove_watcher(prev_camera)
        camera_network.add_watcher(entry.entity)
    end
    pane.mac = entry.mac
    pane.label = entry.name
    pane.camera = entry.entity
    return true
end

local function set_pane_switch(pane: PaneState, name: string, value: boolean): boolean
    if name == "color" then
        pane.color = value
    elseif name == "sound" then
        pane.sound = value
    elseif name == "visible_chat" then
        pane.visible_chat = value
    elseif name == "inspect" then
        pane.inspect = value
    elseif name == "context_menu" then
        pane.context_menu = value
    else
        return false
    end
    return true
end

local function get_pane_switch(pane: PaneState, name: string): boolean?
    if name == "color" then
        return pane.color
    elseif name == "sound" then
        return pane.sound
    elseif name == "visible_chat" then
        return pane.visible_chat
    elseif name == "inspect" then
        return pane.inspect
    elseif name == "context_menu" then
        return pane.context_menu
    end
    return nil
end

local function split_pair(raw: string?): (number?, string?)
    if type(raw) ~= "string" then
        return nil, nil
    end
    local sep = string.find(raw, ":", 1, true)
    if sep == nil then
        return nil, nil
    end
    local pane_id = tonumber(string.sub(raw, 1, sep - 1))
    if pane_id == nil or pane_id < 1 or math.floor(pane_id) ~= pane_id then
        return nil, nil
    end
    return pane_id, string.sub(raw, sep + 1)
end

local function open_window(console: Handle, reader: Handle): ()
    local watch, session = ensure_session(console, reader)
    device_networking.auto_connect(console, reader, true)
    local available = camera_network.discover_cameras(console)
    prune_stale_panes(watch, session, available)
    local remote_rows = if watch.source_mode == "embedded" then remote_client_rows(console) else nil
    ui.open({
        viewer = reader,
        owner = console,
        channel = watch.channel,
        view = camera_console_view.view(console, watch, session, available, remote_rows),
        actions = ACTIONS,
        presentation_key = PRESENTATION,
    })
    -- The engine closes the feeds with the window, and this session outlives it
    -- until the next sweep.
    for _, pane in session.panes do
        if apply_pane_switches(watch, session, pane, true) ~= nil then
            close_pane_feed(session, pane)
        end
    end
end

function camera_console.use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    if ev.implement ~= nil then
        return { replaced = false }
    end
    if not sim.is_powered(ev.subject) then
        notify(ev.actor, MSG_NO_POWER)
        return true
    end
    open_window(ev.subject, ev.actor)
    return true
end

function camera_console.open_remote(
    laptop: Handle,
    actor: Handle,
    _manifest: laptop_apps.AppManifest
): ()
    open_window(laptop, actor)
end

function camera_console.on_remote_close(laptop: Handle, viewer: Handle?): ()
    local key = tostring(laptop)
    local watch = watches[key]
    if watch == nil then
        return
    end
    if viewer == nil then
        for _, reader_key in sorted_reader_keys(watch) do
            drop_reader(watch, reader_key)
        end
        watches[key] = nil
        if laptop.alive then
            sim.tag.remove({ entity = laptop, tag = camera_console.WATCH_TAG })
        end
        return
    end
    drop_reader(watch, tostring(viewer))
    drop_watch_if_empty(laptop, key)
end

function camera_console.sync_remote_sessions(laptop: Handle): ()
    local key = tostring(laptop)
    local watch = watches[key]
    if watch == nil then
        return
    end
    prune(watch, true)
    drop_watch_if_empty(laptop, key)
end

function camera_console.on_camera_unavailable(mac: string): ()
    for _, key in sorted_watch_keys() do
        local watch = watches[key]
        if watch == nil then
            continue
        end
        local dirty = false
        for _, reader_key in sorted_reader_keys(watch) do
            local session = watch.readers[reader_key]
            if session == nil then
                continue
            end
            for _, pane in session.panes do
                if pane.mac == mac then
                    close_pane_feed(session, pane)
                    dirty = true
                end
            end
        end
        if dirty and watch.console.alive then
            push_refresh(watch.console)
        end
    end
end

function camera_console.on_ui_update_done(ev: UiUpdateDonePayload): ()
    if ev.result == "done" or ev.reason == "viewer_disabled" then
        return
    end
    local token = ev.token
    if type(token) ~= "table" then
        return
    end
    local rec = token :: { [string]: unknown }
    if rec.kind ~= UI_UPDATE_TOKEN then
        return
    end
    local console_key = rec.console
    local reader_key = rec.reader
    local token_gen = rec.gen
    if
        type(console_key) ~= "string"
        or type(reader_key) ~= "string"
        or type(token_gen) ~= "number"
    then
        return
    end
    local watch = watches[console_key]
    if watch == nil then
        return
    end
    local session = watch.readers[reader_key]
    if session == nil or session.gen ~= token_gen then
        return
    end
    drop_reader(watch, reader_key)
    drop_watch_if_empty(watch.console, console_key)
end

-- A feed command refused after its call leaves the pane without a picture.
function camera_console.on_feed_done(ev: CameraOpenDonePayload | CameraMoveDonePayload): ()
    if ev.result == "done" or type(ev.token) ~= "table" then
        return
    end
    local rec = ev.token :: { [string]: unknown }
    local console_key, reader_key, pane_id = rec.console, rec.reader, rec.pane
    if
        rec.kind ~= FEED_TOKEN
        or type(console_key) ~= "string"
        or type(reader_key) ~= "string"
        or type(pane_id) ~= "number"
    then
        return
    end
    local watch = watches[console_key]
    local session = if watch ~= nil then watch.readers[reader_key] else nil
    if watch == nil or session == nil or session.gen ~= rec.gen then
        return
    end
    local pane = find_pane(session, pane_id)
    if pane == nil or pane.camera == nil then
        return
    end
    close_pane_feed(session, pane)
    if rec.reopened ~= true then
        notify(session.viewer, MSG_UNAVAILABLE)
    end
    push_refresh(watch.console)
end

function camera_console.on_sweep_page(ev: SweepPagePayload): ()
    if ev.sweep ~= camera_console.REFRESH_SWEEP then
        return
    end
    for _, console in ev.entities do
        local key = tostring(console)
        local current = watches[key]
        if not console.alive then
            if current ~= nil then
                for _, reader_key in sorted_reader_keys(current) do
                    drop_reader(current, reader_key)
                end
                watches[key] = nil
            end
        elseif current == nil or not prune(current, true) then
            if current ~= nil then
                for _, reader_key in sorted_reader_keys(current) do
                    drop_reader(current, reader_key)
                end
            end
            watches[key] = nil
            sim.tag.remove({ entity = console, tag = camera_console.WATCH_TAG })
        else
            device_networking.observe_link_drop(console)
            device_networking.auto_connect(console, nil, true)
            push_refresh(console)
        end
    end
end

local function prune_dead_consoles(): ()
    for _, key in sorted_console_keys() do
        local console = spawned_consoles[key]
        if console ~= nil and not console.alive then
            spawned_consoles[key] = nil
            local watch = watches[key]
            if watch ~= nil then
                for _, reader_key in sorted_reader_keys(watch) do
                    drop_reader(watch, reader_key)
                end
                watches[key] = nil
            end
        end
    end
end

function camera_console.on_network_refresh(device: Handle): ()
    if device.alive and watches[tostring(device)] ~= nil then
        push_refresh(device)
    end
end

function camera_console.on_directory_changed(): ()
    prune_dead_consoles()
    for _, key in sorted_console_keys() do
        local console = spawned_consoles[key]
        if console ~= nil and console.alive then
            device_networking.observe_link_drop(console)
            if sim.is_powered(console) then
                device_networking.auto_connect(console, nil, true)
            end
        end
    end
    for _, key in sorted_watch_keys() do
        local watch = watches[key]
        if watch == nil then
            continue
        end
        if not watch.console.alive then
            for _, reader_key in sorted_reader_keys(watch) do
                drop_reader(watch, reader_key)
            end
            watches[key] = nil
        else
            if spawned_consoles[key] == nil then
                device_networking.observe_link_drop(watch.console)
                local ready = if watch.source_mode == "remote_app"
                    then watch.console.state == "on"
                    else sim.is_powered(watch.console)
                if ready then
                    device_networking.auto_connect(watch.console, nil, true)
                end
            end
            push_refresh(watch.console)
        end
    end
end

function camera_console.on_initialized(ev: EntityInitializeDonePayload): ()
    local console = ev.entity
    if console == nil or not console.alive then
        return
    end
    spawned_consoles[tostring(console)] = console
    if sim.is_powered(console) then
        device_networking.auto_connect(console, nil, true)
    end
end

function camera_console.on_changed(ev: StructureChangedPayload): ()
    local console = ev.structure
    if console == nil or not console.alive then
        return
    end
    spawned_consoles[tostring(console)] = console
    if sim.is_powered(console) then
        device_networking.auto_connect(console, nil, true)
    end
    if watches[tostring(console)] ~= nil then
        push_refresh(console)
    end
end

function camera_console.on_despawn(ev: EntityDespawnDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    prune_dead_consoles()
end

local function disconnect_remote_by_mac(console: Handle, target_mac: string): ()
    for _, watch in remote_watches(console) do
        local link = sim.link_state(watch.console)
        if link ~= nil and link.mac == target_mac then
            for _, reader_key in sorted_reader_keys(watch) do
                local session = watch.readers[reader_key]
                if session ~= nil then
                    notify(session.viewer, MSG_DISCONNECTED)
                    ui.close_all({
                        owner = watch.console,
                        viewer = session.viewer,
                        channel = REMOTE_CHANNEL,
                    })
                    drop_reader(watch, reader_key)
                end
            end
            drop_watch_if_empty(watch.console, tostring(watch.console))
        end
    end
end

function camera_console.act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.channel ~= CHANNEL and ev.channel ~= REMOTE_CHANNEL then
        return { replaced = false }
    end
    local console, actor = ev.subject, ev.actor
    if ev.channel == CHANNEL then
        if not sim.is_powered(console) then
            notify(actor, MSG_NO_POWER)
            return true
        end
    else
        local allowed, refusal_key =
            embedded_system.check_remote_channel(console, actor, REMOTE_CHANNEL)
        if not allowed then
            ui.close_all({ owner = console, viewer = actor, channel = REMOTE_CHANNEL })
            camera_console.on_remote_close(console, actor)
            if refusal_key ~= nil then
                notify(actor, refusal_key)
            end
            return true
        end
    end
    local watch, session = ensure_session(console, actor)
    if device_networking.handle_action(console, ev.action, ev.value, actor, true) then
        push_refresh(console)
        return true
    end
    if ev.action == "add_pane" then
        if #session.panes >= watch.max_panes then
            notify(actor, MSG_PANE_LIMIT)
            push_refresh(console)
            return true
        end
        session.panes[#session.panes + 1] = camera_console_view.new_pane(watch, session)
        append_history(watch, actor, "add_pane", tostring(#session.panes))
        push_refresh(console)
        return true
    elseif ev.action == "remove_pane" then
        local pane_id = tonumber(ev.value)
        if pane_id == nil or #session.panes <= 1 then
            push_refresh(console)
            return true
        end
        local pane, idx = find_pane(session, pane_id)
        if pane ~= nil and idx ~= nil then
            close_pane_feed(session, pane)
            table.remove(session.panes, idx)
            append_history(watch, actor, "remove_pane", tostring(pane_id))
        end
        push_refresh(console)
        return true
    elseif ev.action == "set_panes" then
        local target_count = camera_console.parse_set_panes(
            ev.value,
            watch.source_mode,
            watch.max_panes
        )
        if target_count == nil or target_count == #session.panes then
            push_refresh(console)
            return true
        end
        while #session.panes < target_count do
            session.panes[#session.panes + 1] = camera_console_view.new_pane(watch, session)
        end
        while #session.panes > target_count do
            local idx = #session.panes
            local removed = session.panes[idx]
            session.panes[idx] = nil
            if removed ~= nil then
                close_pane_feed(session, removed)
            end
        end
        append_history(watch, actor, "set_panes", tostring(target_count))
        push_refresh(console)
        return true
    elseif ev.action == "select_camera" then
        local pane_id, mac = split_pair(ev.value)
        if pane_id == nil or mac == nil then
            push_refresh(console)
            return true
        end
        local pane = find_pane(session, pane_id)
        if pane == nil then
            push_refresh(console)
            return true
        end
        if mac == "" then
            close_pane_feed(session, pane)
            push_refresh(console)
            return true
        end
        local available = camera_network.discover_cameras(console)
        local chosen: camera_network.CameraEntry? = nil
        for _, entry in available do
            if entry.mac == mac then
                chosen = entry
                break
            end
        end
        if chosen == nil or not open_or_move_pane(watch, session, pane, chosen) then
            notify(actor, MSG_UNAVAILABLE)
        else
            append_history(watch, actor, "select_camera", chosen.name)
        end
        push_refresh(console)
        return true
    elseif ev.action == "toggle_switch" then
        local pane_id, switch_name = split_pair(ev.value)
        if pane_id == nil or switch_name == nil then
            push_refresh(console)
            return true
        end
        local pane = find_pane(session, pane_id)
        local current_value = if pane ~= nil then get_pane_switch(pane, switch_name) else nil
        if pane == nil or current_value == nil then
            push_refresh(console)
            return true
        end
        local next_value = not current_value
        set_pane_switch(pane, switch_name, next_value)
        if apply_pane_switches(watch, session, pane, false) ~= nil then
            close_pane_feed(session, pane)
            notify(actor, MSG_UNAVAILABLE)
        end
        append_history(
            watch,
            actor,
            "toggle_switch",
            switch_name .. "=" .. (if next_value then "on" else "off")
        )
        push_refresh(console)
        return true
    elseif ev.action == "disconnect_client" then
        local target_mac = ev.value
        if watch.source_mode == "embedded" and type(target_mac) == "string" and target_mac ~= "" then
            disconnect_remote_by_mac(console, target_mac)
            append_history(watch, actor, "disconnect_client", target_mac)
            push_refresh(console)
        end
        return true
    end
    return { replaced = false }
end

return camera_console
