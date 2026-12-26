-- The turbine control window for both local `turbine_computer` consoles
-- (embedded system, operating as `root` with no ID required) and remote
-- `laptop` `.app` windows (`app.turbine_control`, operating as the
-- authenticated user or silicon over the device network). Replies are cached
-- per device and viewer role (regular vs silicon) and pushed per viewer via
-- `ui.update` every 2 s while a reader stays open and authorized.

local actor_context = require("@lib/closets/actor_context")
local connected_clients = require("@lib/connected_clients")
local console_view = require("@lib/power/turbine_console_view")
local device_networking = require("@lib/device_networking")
local embedded_system = require("@lib/embedded_system")
local turbine = require("@lib/power/turbine")
local turbine_service = require("@lib/power/turbine_service")
local laptop_apps = require("@lib/laptop_apps")
local record_lib = require("@lib/power/turbine_record")

local turbine_console = {}

export type SourceMode = console_view.SourceMode
type RequestOptions = console_view.RequestOptions
type SessionSnapshot = console_view.SessionSnapshot
type Watch = console_view.Watch

local CHANNEL = "turbine"
local REMOTE_CHANNEL = "app.turbine_control"
local PRESENTATION = "power/turbine"
local UI_UPDATE_TOKEN = "turbine_console_ui"
local ACTIONS: { [string]: number } = {
    power = 3,
    regulate = 16,
    select = 32,
    disconnect_client = 32,
    network_auto_discover = device_networking.ACTIONS.network_auto_discover,
    network_join = device_networking.ACTIONS.network_join,
    network_disconnect = device_networking.ACTIONS.network_disconnect,
}
table.freeze(ACTIONS)
local REFRESH_SECONDS = 2
local PENDING_SECONDS = 5

turbine_console.CHANNEL = CHANNEL
turbine_console.REMOTE_CHANNEL = REMOTE_CHANNEL
turbine_console.TARGET = "lunatic/tfs:turbine_target"
turbine_console.WATCH_TAG = "lunatic/tfs:turbine_console_watched"
turbine_console.REFRESH_SWEEP = "lunatic/tfs:turbine_console_refresh"
turbine_console.REFRESH_SECONDS = REFRESH_SECONDS

local MESSAGE = "lunatic/tfs:lib.turbine_console."

local REFUSALS: { [string]: boolean } = {
    not_linked = true,
    running = true,
    not_running = true,
    wrecked = true,
    too_fast = true,
}
table.freeze(REFUSALS)

local watches: { [string]: Watch } = {}
local spawned_consoles: { [string]: Handle } = {}
local next_reader_gen = 0

local function is_remote_device(device: Handle): boolean
    return (device.base or device.prototype) == "laptop"
end

local function is_embedded_console(device: Handle): boolean
    return (device.base or device.prototype) == turbine.CONSOLE
end

local function channel_for(device: Handle): string
    return if is_remote_device(device) then REMOTE_CHANNEL else CHANNEL
end

local function mode_for(device: Handle): SourceMode
    return if is_remote_device(device) then "remote_app" else "embedded"
end

local function slot(console: Handle): Watch
    local key = tostring(console)
    local current = watches[key]
    if current == nil then
        local created: Watch = {
            console = console,
            source_mode = mode_for(console),
            channel = channel_for(console),
            readers = {},
            reader_gen = {},
            regular = console_view.new_snapshot(),
            silicon = console_view.new_snapshot(),
        }
        watches[key] = created
        return created
    end
    return current
end

local function selected(console: Handle): string?
    local target = sim.field.get(console, turbine_console.TARGET)
    return if type(target) == "string" and target ~= "" then target else nil
end

local function sorted_reader_keys(watch: Watch): { string }
    local keys: { string } = {}
    for reader_key in watch.readers do
        keys[#keys + 1] = reader_key
    end
    table.sort(keys)
    return keys
end

local function sorted_watch_keys(): { string }
    local keys: { string } = {}
    for key in watches do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local function sorted_spawned_console_keys(): { string }
    local keys: { string } = {}
    for key in spawned_consoles do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local function link_target(console: Handle, target_mac: string): ()
    sim.field.set({
        entity = console,
        key = turbine_console.TARGET,
        value = target_mac,
    })
    local watch = watches[tostring(console)]
    if watch ~= nil then
        console_view.reset_snapshot(watch.regular)
        console_view.reset_snapshot(watch.silicon)
    end
end

local function auto_link_console(console: Handle): boolean
    if not console.alive or not is_embedded_console(console) then
        return false
    end
    if selected(console) ~= nil then
        return false
    end
    local rows = turbine_service.candidates(console, false)
    local first = rows[1]
    if first == nil then
        return false
    end
    link_target(console, first.mac)
    return true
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

local function has_readers(watch: Watch): boolean
    for _ in watch.readers do
        return true
    end
    return false
end

local function drop_watch_if_empty(console: Handle, key: string): ()
    local current = watches[key]
    if current == nil or has_readers(current) then
        return
    end
    watches[key] = nil
    if console.alive then
        sim.tag.remove({ entity = console, tag = turbine_console.WATCH_TAG })
    end
end

local function drop_reader(watch: Watch, reader_key: string): ()
    watch.readers[reader_key] = nil
    watch.reader_gen[reader_key] = nil
end

-- Nothing refreshes the window of a dropped reader again, so it would keep its
-- last picture. The engine shuts one out of reach, never one on a dark machine.
local function close_window(watch: Watch, reader: Handle): ()
    if watch.console.alive then
        ui.close_all({ owner = watch.console, viewer = reader, channel = watch.channel })
    end
end

local function prune(watch: Watch, close_unauthorized: boolean): (number, { string })
    local keys = sorted_reader_keys(watch)
    local reader_count = 0
    for _, key in keys do
        local reader = watch.readers[key]
        if reader == nil then
            continue
        end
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
                reader_count += 1
            else
                drop_reader(watch, key)
            end
        elseif reader_in_reach(watch, reader) then
            reader_count += 1
        else
            drop_reader(watch, key)
            if close_unauthorized then
                close_window(watch, reader)
            end
        end
    end
    return reader_count, keys
end

-- Push each open reader's own view via `ui.update` so silicon and non-silicon
-- viewers sharing one device never see each other's candidates or telemetry.
local function refresh(console: Handle): ()
    local key = tostring(console)
    local watch = watches[key]
    if watch == nil or not console.alive then
        return
    end
    local reader_count, reader_keys = prune(watch, true)
    local target = selected(console)
    local refresh_cache: console_view.RefreshCache? =
        if reader_count > 1
            then { regular = nil, silicon = nil, device_history = nil }
            else nil
    for _, reader_key in reader_keys do
        local reader = watch.readers[reader_key]
        if reader == nil then
            continue
        end
        local refused = ui.update({
            viewer = reader,
            owner = console,
            channel = watch.channel,
            view = console_view.view(console, watch, target, reader, refresh_cache),
            actions = ACTIONS,
            token = {
                kind = UI_UPDATE_TOKEN,
                console = key,
                reader = reader_key,
                gen = watch.reader_gen[reader_key],
            },
        })
        if refused ~= nil then
            drop_reader(watch, reader_key)
            close_window(watch, reader)
        end
    end
    drop_watch_if_empty(console, key)
end

-- Send one operation at the linked rotor. Regular and silicon sessions track
-- independent pending state so neither interferes with the other.
local function request(console: Handle, op: string, opts: RequestOptions?): boolean
    local target = selected(console)
    if target == nil then
        return false
    end
    local link = sim.link_state(console)
    if link == nil or link.suspended or link.parent == nil then
        return false
    end
    local watch = slot(console)
    local actor = if opts ~= nil then opts.actor else nil
    local for_silicon = console_view.is_silicon_viewer(watch, actor)
    local snap = if for_silicon then watch.silicon else watch.regular
    local now = sim.tick()
    local is_poll = op == "status"
    if is_poll then
        if
            (
                snap.status_pending_since > 0
                and now - snap.status_pending_since <= sim.ticks(PENDING_SECONDS)
            )
            or (snap.pending_op ~= nil and now - snap.pending_since <= sim.ticks(PENDING_SECONDS))
        then
            return false
        end
        snap.status_pending_since = now
    else
        if snap.pending_op ~= nil and now - snap.pending_since <= sim.ticks(PENDING_SECONDS) then
            return false
        end
        snap.pending_op = op
        snap.pending_actor = actor
        snap.pending_since = now
    end
    sim.link.send({
        subject = console,
        to = target,
        service = turbine_service.SERVICE,
        payload = console_view.build_request_payload(console, watch, op, opts, for_silicon),
        request = true,
        token = if for_silicon then "silicon" else "regular",
    })
    return true
end

local function poll_active_sessions(
    console: Handle,
    watch: Watch,
    only_when_missing: boolean
): boolean
    if watch.source_mode == "embedded" then
        if only_when_missing and (watch.regular.status ~= nil or watch.regular.revoked) then
            return false
        end
        return request(console, "status", nil)
    end
    local regular_reader: Handle? = nil
    local silicon_reader: Handle? = nil
    for _, reader_key in sorted_reader_keys(watch) do
        local reader = watch.readers[reader_key]
        if reader ~= nil and reader.alive then
            if connected_clients.actor_is_silicon(reader) then
                if silicon_reader == nil then
                    silicon_reader = reader
                end
            elseif regular_reader == nil then
                regular_reader = reader
            end
            if regular_reader ~= nil and silicon_reader ~= nil then
                break
            end
        end
    end
    local sent = false
    if
        regular_reader ~= nil
        and not watch.regular.revoked
        and (not only_when_missing or watch.regular.status == nil)
    then
        sent = request(console, "status", { actor = regular_reader }) or sent
    end
    if silicon_reader ~= nil and (not only_when_missing or watch.silicon.status == nil) then
        sent = request(console, "status", { actor = silicon_reader }) or sent
    end
    return sent
end

local function sync_network_online(device: Handle, watch: Watch): boolean
    local link = sim.link_state(device)
    local network_online = link ~= nil and not link.suspended and link.parent ~= nil
    if not network_online then
        console_view.clear_snapshot_telemetry(watch.regular)
        console_view.clear_snapshot_telemetry(watch.silicon)
    end
    return network_online
end

local function watch_reader(console: Handle, reader: Handle): Watch
    local current = slot(console)
    local reader_key = tostring(reader)
    next_reader_gen += 1
    current.readers[reader_key] = reader
    current.reader_gen[reader_key] = next_reader_gen
    sim.tag.add({ entity = console, tag = turbine_console.WATCH_TAG })
    return current
end

local function open_embedded(console: Handle, reader: Handle): ()
    local watch = watch_reader(console, reader)
    watch.source_mode = "embedded"
    watch.channel = CHANNEL
    device_networking.auto_connect(console, reader, false)
    auto_link_console(console)
    ui.open({
        viewer = reader,
        owner = console,
        channel = CHANNEL,
        view = console_view.view(console, watch, selected(console), reader),
        actions = ACTIONS,
        presentation_key = PRESENTATION,
    })
    request(console, "connect", { actor = reader })
end

local function say(actor: Handle?, key: string): ()
    if actor ~= nil and actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    end
end

-- Every key this module sends, for the roster file to define.
function turbine_console.message_keys(): { string }
    return {
        MESSAGE .. "unlinked",
        MESSAGE .. "unreachable",
        MESSAGE .. "revoked",
        MESSAGE .. "unauthorized",
    }
end

-- Clear cached console watch state on round bootstrap.
function turbine_console.reset(): ()
    table.clear(watches)
    table.clear(spawned_consoles)
    next_reader_gen = 0
end

-- Track spawned embedded consoles and auto-link when a turbine is ready.
function turbine_console.on_initialized(ev: EntityInitializeDonePayload): ()
    local console = ev.entity
    if not console.alive or not is_embedded_console(console) then
        return
    end
    spawned_consoles[tostring(console)] = console
    auto_link_console(console)
end

-- Prune despawned embedded consoles from auto-link and watch tracking.
function turbine_console.on_despawn(ev: EntityDespawnDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    for _, key in sorted_spawned_console_keys() do
        local console = spawned_consoles[key]
        if console ~= nil and not console.alive then
            spawned_consoles[key] = nil
            watches[key] = nil
        end
    end
end

-- Drop one remote viewer (or every viewer when `viewer` is nil) from a laptop watch.
function turbine_console.on_remote_close(laptop: Handle, viewer: Handle?): ()
    local key = tostring(laptop)
    local watch = watches[key]
    if watch == nil then
        return
    end
    if viewer == nil then
        watches[key] = nil
        if laptop.alive then
            sim.tag.remove({ entity = laptop, tag = turbine_console.WATCH_TAG })
        end
        return
    end
    drop_reader(watch, tostring(viewer))
    drop_watch_if_empty(laptop, key)
end

-- Re-verify every open remote viewer on `laptop` after card or `.app` changes.
function turbine_console.sync_remote_sessions(laptop: Handle): ()
    local key = tostring(laptop)
    local watch = watches[key]
    if watch == nil then
        return
    end
    prune(watch, true)
    drop_watch_if_empty(laptop, key)
end

-- Drop viewers whose window closed (`wrong_provider`, `out_of_reach`, etc.) so
-- closed remote windows stop triggering 2 s status polls.
function turbine_console.on_ui_update_done(ev: UiUpdateDonePayload): ()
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
    local reader = if watch ~= nil then watch.readers[reader_key] else nil
    if watch == nil or reader == nil or watch.reader_gen[reader_key] ~= token_gen then
        return
    end
    drop_reader(watch, reader_key)
    close_window(watch, reader)
    drop_watch_if_empty(watch.console, console_key)
end

-- Paged 2 s sweep of watched consoles and open remote laptop app windows.
function turbine_console.on_sweep_page(ev: SweepPagePayload): ()
    if ev.sweep ~= turbine_console.REFRESH_SWEEP then
        return
    end
    for _, console in ev.entities do
        local key = tostring(console)
        local current = watches[key]
        if not console.alive then
            watches[key] = nil
        elseif current == nil or prune(current, true) == 0 then
            watches[key] = nil
            sim.tag.remove({ entity = console, tag = turbine_console.WATCH_TAG })
        else
            device_networking.observe_link_drop(console)
            if current.source_mode == "embedded" then
                device_networking.auto_connect(console, nil, false)
            end
            if selected(console) ~= nil then
                if not poll_active_sessions(console, current, false) then
                    refresh(console)
                end
            else
                refresh(console)
            end
        end
    end
end

-- Launch the turbine remote app on `laptop` from an installed `.app` manifest.
function turbine_console.open_remote(
    laptop: Handle,
    actor: Handle,
    manifest: laptop_apps.AppManifest
): ()
    local watch = watch_reader(laptop, actor)
    watch.source_mode = "remote_app"
    watch.channel = REMOTE_CHANNEL
    local snap = console_view.snapshot_for(watch, actor)
    snap.revoked = false
    if manifest.target_mac ~= nil and manifest.target_mac ~= "" then
        local current_target = selected(laptop)
        if current_target ~= manifest.target_mac then
            link_target(laptop, manifest.target_mac)
        end
    end
    ui.open({
        viewer = actor,
        owner = laptop,
        channel = REMOTE_CHANNEL,
        view = console_view.view(laptop, watch, selected(laptop), actor),
        actions = ACTIONS,
        presentation_key = PRESENTATION,
    })
    if selected(laptop) ~= nil then
        request(laptop, "connect", { actor = actor })
    end
end

-- Target MAC to embed in a downloaded `turbine_control.app` manifest.
function turbine_console.target_mac_of(target: Handle): string?
    if turbine.is_core(target) then
        local link = sim.link_state(target)
        return if link ~= nil then link.mac else nil
    end
    return selected(target)
end

-- Clear revocation on the target rotor (directly or via the console's selected
-- rotor) when a laptop re-downloads the app in person.
function turbine_console.reauthorize_target(target: Handle, laptop_mac: string): ()
    local rotor: Handle? = nil
    if turbine.is_core(target) then
        rotor = target
    else
        local mac = selected(target)
        if mac ~= nil then
            rotor = turbine_service.find_rotor_on_hub(target, mac)
        end
    end
    if rotor == nil or not rotor.alive then
        return
    end
    connected_clients.clear_revocation(rotor, laptop_mac)
    local rotor_link = sim.link_state(rotor)
    local rotor_mac = if rotor_link ~= nil then rotor_link.mac else nil
    if rotor_mac == nil then
        return
    end
    for _, key in sorted_watch_keys() do
        local watch = watches[key]
        if watch ~= nil and watch.console.alive and selected(watch.console) == rotor_mac then
            local link = sim.link_state(watch.console)
            if link ~= nil and link.mac == laptop_mac then
                watch.regular.revoked = false
                refresh(watch.console)
            end
        end
    end
end

-- `link.service.reply` on either `turbine_computer` or `laptop`.
function turbine_console.on_reply(ev: LinkServiceReplyPayload): ()
    local console = ev.self
    if ev.service ~= turbine_service.SERVICE or not console.alive then
        return
    end
    if selected(console) ~= ev.from then
        return
    end
    local watch = watches[tostring(console)]
    if watch == nil then
        return
    end
    local reply = turbine_service.sanitize_reply(ev.payload)
    if reply == nil then
        console_view.clear_snapshot_telemetry(watch.regular)
        watch.regular.pending_actor, watch.regular.pending_op = nil, nil
        watch.regular.status_pending_since = 0
        console_view.clear_snapshot_telemetry(watch.silicon)
        watch.silicon.pending_actor, watch.silicon.pending_op = nil, nil
        watch.silicon.status_pending_since = 0
        refresh(console)
        return
    end
    local snap = if reply.silicon == true then watch.silicon else watch.regular
    if reply.op == "status" then
        snap.status_pending_since = 0
    end
    local actor: Handle? = nil
    if snap.pending_op == reply.op then
        actor = snap.pending_actor
        snap.pending_actor, snap.pending_op = nil, nil
    end
    if reply.revoked == true or reply.reason == "revoked" then
        snap.revoked = true
        console_view.clear_snapshot_telemetry(snap)
        if actor ~= nil and reply.op ~= "status" then
            say(actor, MESSAGE .. "revoked")
        end
        refresh(console)
        return
    end
    snap.revoked = false
    snap.status = reply.status
    snap.status_mac = if reply.status ~= nil then ev.from else nil
    snap.privileged = reply.privileged == true
    snap.clients = if snap.privileged then reply.clients else nil
    snap.history = if snap.privileged then reply.history else nil
    if not reply.ok and actor ~= nil and reply.reason ~= nil then
        if REFUSALS[reply.reason] then
            say(actor, record_lib.MESSAGE .. reply.reason)
        elseif reply.reason == "unauthorized" then
            say(actor, MESSAGE .. "unauthorized")
        elseif reply.op ~= "status" then
            say(actor, MESSAGE .. "unreachable")
        end
    end
    refresh(console)
end

-- A request the link never delivered settles here; the window clears its cache.
function turbine_console.on_send_done(ev: LinkServiceSendDonePayload): ()
    local console = ev.self
    if
        console == nil
        or ev.service ~= turbine_service.SERVICE
        or ev.result == "done"
        or not console.alive
    then
        return
    end
    local proto = console.base or console.prototype
    if proto ~= turbine.CONSOLE and proto ~= "laptop" then
        return
    end
    if ev.to ~= selected(console) then
        return
    end
    local watch = watches[tostring(console)]
    if watch == nil then
        return
    end
    local snap = if ev.token == "silicon" then watch.silicon else watch.regular
    local ordered = snap.pending_op ~= nil and snap.status_pending_since == 0
    local actor = if ordered then snap.pending_actor else nil
    snap.pending_actor, snap.pending_op = nil, nil
    snap.status_pending_since = 0
    console_view.clear_snapshot_telemetry(snap)
    say(actor, MESSAGE .. "unreachable")
    refresh(console)
end

-- Refresh an open console or remote app window after a network join or release.
function turbine_console.on_network_refresh(device: Handle): ()
    if not device.alive then
        return
    end
    local key = tostring(device)
    local watch = watches[key]
    if watch == nil then
        if is_embedded_console(device) then
            auto_link_console(device)
        end
        return
    end
    if watch.source_mode == "embedded" then
        auto_link_console(device)
    end
    local network_online = sync_network_online(device, watch)
    refresh(device)
    if network_online and watches[key] ~= nil and selected(device) ~= nil then
        poll_active_sessions(device, watch, false)
    end
end

-- The candidate list and network online status follow the forest.
function turbine_console.on_directory_changed(): ()
    for _, key in sorted_spawned_console_keys() do
        local console = spawned_consoles[key]
        if console == nil then
            continue
        end
        if not console.alive then
            spawned_consoles[key] = nil
        else
            auto_link_console(console)
        end
    end
    for _, key in sorted_watch_keys() do
        local watch = watches[key]
        if watch == nil then
            continue
        end
        if not watch.console.alive then
            watches[key] = nil
        else
            device_networking.observe_link_drop(watch.console)
            if watch.source_mode == "embedded" then
                device_networking.auto_connect(watch.console, nil, false)
                auto_link_console(watch.console)
            end
            local network_online = sync_network_online(watch.console, watch)
            refresh(watch.console)
            if network_online and watches[key] ~= nil and selected(watch.console) ~= nil then
                poll_active_sessions(watch.console, watch, true)
            end
        end
    end
end

-- `interaction.use` on `turbine_computer`: an empty hand opens a powered console.
function turbine_console.use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    if ev.implement ~= nil then
        return { replaced = false }
    end
    if not sim.is_powered(ev.subject) then
        return true
    end
    open_embedded(ev.subject, ev.actor)
    return true
end

-- What a power press asks of the rotor: `on` or `off`, whichever its button
-- offered. Nothing when the rotor already stands so, which it may have come to
-- by itself while the press was on its way.
function turbine_console.power_op(wanted: string?, active: boolean): ("start" | "stop")?
    if wanted == "on" and not active then
        return "start"
    elseif wanted == "off" and active then
        return "stop"
    end
    return nil
end

-- `interaction.act` on either the embedded console (`turbine`) or a remote
-- laptop app (`app.turbine_control`).
function turbine_console.act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.channel ~= CHANNEL and ev.channel ~= REMOTE_CHANNEL then
        return { replaced = false }
    end
    local console, actor = ev.subject, ev.actor
    if ev.channel == CHANNEL then
        if not sim.is_powered(console) then
            return true
        end
    else
        local allowed, refusal_key =
            embedded_system.check_remote_channel(console, actor, REMOTE_CHANNEL)
        if not allowed then
            ui.close_all({ owner = console, viewer = actor, channel = REMOTE_CHANNEL })
            turbine_console.on_remote_close(console, actor)
            if refusal_key ~= nil then
                say(actor, refusal_key)
            end
            return true
        end
    end
    local watch = watch_reader(console, actor)
    local snap = console_view.snapshot_for(watch, actor)
    if
        device_networking.handle_action(
            console,
            ev.action,
            ev.value,
            actor,
            console_view.default_auto_discover(watch)
        )
    then
        refresh(console)
        return true
    end
    if ev.action == "select" then
        local wanted = ev.value
        local silicon = console_view.is_silicon_viewer(watch, actor)
        for _, row in console_view.candidates(console, silicon) do
            if row.mac == wanted then
                link_target(console, row.mac)
                refresh(console)
                request(console, "connect", { actor = actor })
                return true
            end
        end
        say(actor, MESSAGE .. "unreachable")
        refresh(console)
        return true
    end
    if selected(console) == nil then
        say(actor, MESSAGE .. "unlinked")
        refresh(console)
        return true
    end
    local link = sim.link_state(console)
    if link == nil or link.suspended or link.parent == nil then
        say(actor, MESSAGE .. "unreachable")
        refresh(console)
        return true
    end
    if ev.action == "power" then
        local status = snap.status
        if status == nil or snap.status_mac ~= selected(console) then
            request(console, "connect", { actor = actor })
            return true
        end
        local op = turbine_console.power_op(ev.value, status.active)
        if op ~= nil then
            request(console, op, { actor = actor })
        end
    elseif ev.action == "regulate" then
        local fraction = tonumber(ev.value)
        if fraction ~= nil and fraction == fraction and math.abs(fraction) ~= math.huge then
            request(console, "set_intake", { intake = fraction, actor = actor })
        end
    elseif ev.action == "disconnect_client" then
        local target_mac = ev.value
        if type(target_mac) == "string" and target_mac ~= "" then
            request(console, "disconnect_client", { client_mac = target_mac, actor = actor })
        end
    else
        return { replaced = false }
    end
    return true
end

return turbine_console
