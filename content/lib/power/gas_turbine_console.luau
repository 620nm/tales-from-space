-- The gas turbine control window for both local `turbine_computer` consoles
-- (embedded system, operating as `root` with no ID required) and remote
-- `laptop` `.app` windows (`app.gas_turbine_control`, operating as the
-- authenticated user or silicon over the device network). Replies are cached
-- per device and viewer role (regular vs silicon) and pushed per viewer via
-- `ui.update` every 2 s while a reader stays open and authorized.

local actor_context = require("@lib/closets/actor_context")
local connected_clients = require("@lib/connected_clients")
local embedded_system = require("@lib/embedded_system")
local gas_turbine = require("@lib/power/gas_turbine")
local gas_turbine_service = require("@lib/power/gas_turbine_service")
local laptop_apps = require("@lib/laptop_apps")
local record_lib = require("@lib/power/gas_turbine_record")

local gas_turbine_console = {}

export type SourceMode = "embedded" | "remote_app"

type RequestOptions = {
    intake: number?,
    client_mac: string?,
    actor: Handle?,
}

type SessionSnapshot = {
    status: gas_turbine_service.Status?,
    status_mac: string?,
    privileged: boolean,
    revoked: boolean,
    clients: { connected_clients.ClientRecord }?,
    history: { connected_clients.HistoryEntry }?,
    pending_op: string?,
    pending_actor: Handle?,
    pending_since: number,
    status_pending_since: number,
}

type Watch = {
    console: Handle,
    source_mode: SourceMode,
    channel: string,
    readers: { [string]: Handle },
    reader_gen: { [string]: number },
    regular: SessionSnapshot,
    silicon: SessionSnapshot,
}

local CHANNEL = "turbine"
local REMOTE_CHANNEL = "app.gas_turbine_control"
local PRESENTATION = "power/turbine"
local UI_UPDATE_TOKEN = "gas_turbine_console_ui"
local ACTIONS: { [string]: number } = {
    toggle_power = 0,
    regulate = 16,
    select = 32,
    disconnect_client = 32,
}
table.freeze(ACTIONS)
local REFRESH_SECONDS = 2
local PENDING_SECONDS = 5

gas_turbine_console.CHANNEL = CHANNEL
gas_turbine_console.REMOTE_CHANNEL = REMOTE_CHANNEL
gas_turbine_console.TARGET = "lunatic/tfs:turbine_target"
gas_turbine_console.WATCH_TAG = "lunatic/tfs:turbine_console_watched"
gas_turbine_console.REFRESH_SWEEP = "lunatic/tfs:turbine_console_refresh"
gas_turbine_console.REFRESH_SECONDS = REFRESH_SECONDS

local MESSAGE = "lunatic/tfs:lib.gas_turbine_console."

local REFUSALS: { [string]: boolean } = {
    not_linked = true,
    running = true,
    not_running = true,
    wrecked = true,
    too_fast = true,
}
table.freeze(REFUSALS)

local watches: { [string]: Watch } = {}
local next_reader_gen = 0

local function new_snapshot(): SessionSnapshot
    return {
        status = nil,
        status_mac = nil,
        privileged = false,
        revoked = false,
        clients = nil,
        history = nil,
        pending_op = nil,
        pending_actor = nil,
        pending_since = 0,
        status_pending_since = 0,
    }
end

local function clear_snapshot_telemetry(snap: SessionSnapshot): ()
    snap.status = nil
    snap.status_mac = nil
    snap.clients = nil
    snap.history = nil
    snap.privileged = false
end

local function reset_snapshot(snap: SessionSnapshot): ()
    clear_snapshot_telemetry(snap)
    snap.revoked = false
    snap.pending_op = nil
    snap.pending_actor = nil
    snap.pending_since = 0
    snap.status_pending_since = 0
end

local function is_remote_device(device: Handle): boolean
    return (device.base or device.prototype) == "laptop"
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
            regular = new_snapshot(),
            silicon = new_snapshot(),
        }
        watches[key] = created
        return created
    end
    return current
end

local function selected(console: Handle): string?
    local target = sim.field.get(console, gas_turbine_console.TARGET)
    return if type(target) == "string" and target ~= "" then target else nil
end

local function is_silicon_viewer(watch: Watch, viewer: Handle?): boolean
    return watch.source_mode == "remote_app" and connected_clients.actor_is_silicon(viewer)
end

local function snapshot_for(watch: Watch, viewer: Handle?): SessionSnapshot
    return if is_silicon_viewer(watch, viewer) then watch.silicon else watch.regular
end

-- The candidates as the window spells them: duplicate names carry their MAC.
local function candidates(console: Handle, network_wide: boolean): { gas_turbine_service.Candidate }
    local rows = gas_turbine_service.candidates(console, network_wide)
    local names: { [string]: number } = {}
    for _, row in rows do
        names[row.name] = (names[row.name] or 0) + 1
    end
    for _, row in rows do
        if names[row.name] > 1 then
            row.name = row.name .. " [" .. row.mac .. "]"
        end
    end
    return rows
end

local function view(console: Handle, viewer: Handle): { [string]: unknown }
    local watch = slot(console)
    local target = selected(console)
    local link = sim.link_state(console)
    local network_online = link ~= nil and not link.suspended and link.parent ~= nil
    local silicon = is_silicon_viewer(watch, viewer)
    local snap = if silicon then watch.silicon else watch.regular
    local rows: { { mac: string, name: string, selected: boolean } } = {}
    local available = false
    for _, row in candidates(console, silicon) do
        local mine = row.mac == target
        available = available or mine
        rows[#rows + 1] = { mac = row.mac, name = row.name, selected = mine }
    end
    local out: { [string]: unknown } = {
        kind = "turbine",
        source_mode = watch.source_mode,
        network_online = network_online,
        revoked = snap.revoked,
        self_mac = if link ~= nil then link.mac else nil,
        privileged = snap.privileged and not snap.revoked,
        linked = target ~= nil,
        selected = target,
        available = available,
        candidates = rows,
        connected = false,
    }
    local status = snap.status
    if
        status ~= nil
        and target ~= nil
        and snap.status_mac == target
        and available
        and not snap.revoked
        and network_online
    then
        out.connected = status.connected
        out.active = status.active
        out.rpm = status.rpm
        out.power_w = status.power_w
        out.integrity = status.integrity
        out.max_rpm = status.max_rpm
        out.max_temperature_k = status.max_temperature_k
        out.intake_k = status.intake_k
        out.intake = status.intake
        if snap.privileged then
            out.clients = snap.clients or {}
            out.history = snap.history or {}
        end
    end
    return out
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
        sim.tag.remove({ entity = console, tag = gas_turbine_console.WATCH_TAG })
    end
end

local function drop_reader(watch: Watch, reader_key: string): ()
    watch.readers[reader_key] = nil
    watch.reader_gen[reader_key] = nil
end

local function prune(watch: Watch, close_unauthorized: boolean): boolean
    local any = false
    for key, reader in watch.readers do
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
        end
    end
    return any
end

-- Push each open reader's own view via `ui.update` so silicon and non-silicon
-- viewers sharing one device never see each other's candidates or telemetry.
local function refresh(console: Handle): ()
    local key = tostring(console)
    local watch = watches[key]
    if watch == nil or not console.alive then
        return
    end
    prune(watch, true)
    local snapshot_keys: { string } = {}
    local snapshot_readers: { Handle } = {}
    for reader_key, reader in watch.readers do
        snapshot_keys[#snapshot_keys + 1] = reader_key
        snapshot_readers[#snapshot_readers + 1] = reader
    end
    for index = 1, #snapshot_keys do
        local reader_key = snapshot_keys[index]
        local reader = snapshot_readers[index]
        local refused = ui.update({
            viewer = reader,
            owner = console,
            channel = watch.channel,
            view = view(console, reader),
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
        end
    end
    drop_watch_if_empty(console, key)
end

local function build_request_payload(
    console: Handle,
    watch: Watch,
    op: string,
    opts: RequestOptions?,
    for_silicon: boolean
): { [string]: unknown }
    local payload: { [string]: unknown } = {
        op = op,
        intake = if opts ~= nil then opts.intake else nil,
        client_mac = if opts ~= nil then opts.client_mac else nil,
    }
    if watch.source_mode == "embedded" then
        payload.client_kind = "embedded"
        payload.client_name = console.name or "gas turbine control computer"
        payload.actor_kind = "root"
    else
        local actor = if opts ~= nil then opts.actor else nil
        payload.client_kind = "laptop"
        payload.client_name = console.name or "laptop"
        payload.actor_kind = if for_silicon then "silicon" else "user"
        payload.actor_name = connected_clients.resolve_actor_name(actor, console)
    end
    return payload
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
    local for_silicon = is_silicon_viewer(watch, actor)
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
        service = gas_turbine_service.SERVICE,
        payload = build_request_payload(console, watch, op, opts, for_silicon),
        request = true,
        token = if for_silicon then "silicon" else "regular",
    })
    return true
end

local function poll_active_sessions(console: Handle, watch: Watch): boolean
    if watch.source_mode == "embedded" then
        return request(console, "status", nil)
    end
    local regular_reader: Handle? = nil
    local silicon_reader: Handle? = nil
    for _, reader in watch.readers do
        if reader.alive then
            if connected_clients.actor_is_silicon(reader) then
                if silicon_reader == nil then
                    silicon_reader = reader
                end
            elseif regular_reader == nil then
                regular_reader = reader
            end
        end
    end
    local sent = false
    if regular_reader ~= nil and not watch.regular.revoked then
        sent = request(console, "status", { actor = regular_reader }) or sent
    end
    if silicon_reader ~= nil then
        sent = request(console, "status", { actor = silicon_reader }) or sent
    end
    return sent
end

local function watch_reader(console: Handle, reader: Handle): Watch
    local current = slot(console)
    local reader_key = tostring(reader)
    next_reader_gen += 1
    current.readers[reader_key] = reader
    current.reader_gen[reader_key] = next_reader_gen
    sim.tag.add({ entity = console, tag = gas_turbine_console.WATCH_TAG })
    return current
end

local function open_embedded(console: Handle, reader: Handle): ()
    local watch = watch_reader(console, reader)
    watch.source_mode = "embedded"
    watch.channel = CHANNEL
    ui.open({
        viewer = reader,
        owner = console,
        channel = CHANNEL,
        view = view(console, reader),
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
function gas_turbine_console.message_keys(): { string }
    return {
        MESSAGE .. "unlinked",
        MESSAGE .. "unreachable",
        MESSAGE .. "revoked",
        MESSAGE .. "unauthorized",
    }
end

-- Clear cached console watch state on round bootstrap.
function gas_turbine_console.reset(): ()
    table.clear(watches)
    next_reader_gen = 0
end

-- Drop one remote viewer (or every viewer when `viewer` is nil) from a laptop watch.
function gas_turbine_console.on_remote_close(laptop: Handle, viewer: Handle?): ()
    local key = tostring(laptop)
    local watch = watches[key]
    if watch == nil then
        return
    end
    if viewer == nil then
        watches[key] = nil
        if laptop.alive then
            sim.tag.remove({ entity = laptop, tag = gas_turbine_console.WATCH_TAG })
        end
        return
    end
    drop_reader(watch, tostring(viewer))
    drop_watch_if_empty(laptop, key)
end

-- Re-verify every open remote viewer on `laptop` after card or `.app` changes.
function gas_turbine_console.sync_remote_sessions(laptop: Handle): ()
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
function gas_turbine_console.on_ui_update_done(ev: UiUpdateDonePayload): ()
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
    if
        watch == nil
        or watch.readers[reader_key] == nil
        or watch.reader_gen[reader_key] ~= token_gen
    then
        return
    end
    drop_reader(watch, reader_key)
    drop_watch_if_empty(watch.console, console_key)
end

-- Paged 2 s sweep of watched consoles and open remote laptop app windows.
function gas_turbine_console.on_sweep_page(ev: SweepPagePayload): ()
    if ev.sweep ~= gas_turbine_console.REFRESH_SWEEP then
        return
    end
    for _, console in ev.entities do
        local key = tostring(console)
        local current = watches[key]
        if not console.alive then
            watches[key] = nil
        elseif current == nil or not prune(current, true) then
            watches[key] = nil
            sim.tag.remove({ entity = console, tag = gas_turbine_console.WATCH_TAG })
        elseif selected(console) ~= nil then
            if not poll_active_sessions(console, current) then
                refresh(console)
            end
        else
            refresh(console)
        end
    end
end

-- Launch the gas turbine remote app on `laptop` from an installed `.app` manifest.
function gas_turbine_console.open_remote(
    laptop: Handle,
    actor: Handle,
    manifest: laptop_apps.AppManifest
): ()
    local watch = watch_reader(laptop, actor)
    watch.source_mode = "remote_app"
    watch.channel = REMOTE_CHANNEL
    local snap = snapshot_for(watch, actor)
    snap.revoked = false
    if manifest.target_mac ~= nil and manifest.target_mac ~= "" then
        local current_target = selected(laptop)
        if current_target ~= manifest.target_mac then
            sim.field.set({
                entity = laptop,
                key = gas_turbine_console.TARGET,
                value = manifest.target_mac,
            })
            reset_snapshot(watch.regular)
            reset_snapshot(watch.silicon)
        end
    end
    ui.open({
        viewer = actor,
        owner = laptop,
        channel = REMOTE_CHANNEL,
        view = view(laptop, actor),
        actions = ACTIONS,
        presentation_key = PRESENTATION,
    })
    if selected(laptop) ~= nil then
        request(laptop, "connect", { actor = actor })
    end
end

-- Target MAC to embed in a downloaded `gas_turbine_control.app` manifest.
function gas_turbine_console.target_mac_of(target: Handle): string?
    if gas_turbine.is_core(target) then
        local link = sim.link_state(target)
        return if link ~= nil then link.mac else nil
    end
    return selected(target)
end

-- Clear revocation on the target rotor (directly or via the console's selected
-- rotor) when a laptop re-downloads the app in person.
function gas_turbine_console.reauthorize_target(target: Handle, laptop_mac: string): ()
    local rotor: Handle? = nil
    if gas_turbine.is_core(target) then
        rotor = target
    else
        local mac = selected(target)
        if mac ~= nil then
            rotor = gas_turbine_service.find_rotor_on_hub(target, mac)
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
    local targets: { Watch } = {}
    for _, watch in watches do
        targets[#targets + 1] = watch
    end
    for _, watch in targets do
        if watch.console.alive and selected(watch.console) == rotor_mac then
            local link = sim.link_state(watch.console)
            if link ~= nil and link.mac == laptop_mac then
                watch.regular.revoked = false
                refresh(watch.console)
            end
        end
    end
end

-- `link.service.reply` on either `turbine_computer` or `laptop`.
function gas_turbine_console.on_reply(ev: LinkServiceReplyPayload): ()
    local console = ev.self
    if ev.service ~= gas_turbine_service.SERVICE or not console.alive then
        return
    end
    if selected(console) ~= ev.from then
        return
    end
    local watch = watches[tostring(console)]
    if watch == nil then
        return
    end
    local reply = gas_turbine_service.sanitize_reply(ev.payload)
    if reply == nil then
        clear_snapshot_telemetry(watch.regular)
        watch.regular.pending_actor, watch.regular.pending_op = nil, nil
        watch.regular.status_pending_since = 0
        clear_snapshot_telemetry(watch.silicon)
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
        clear_snapshot_telemetry(snap)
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
function gas_turbine_console.on_send_done(ev: LinkServiceSendDonePayload): ()
    local console = ev.self
    if
        console == nil
        or ev.service ~= gas_turbine_service.SERVICE
        or ev.result == "done"
        or not console.alive
    then
        return
    end
    local proto = console.base or console.prototype
    if proto ~= gas_turbine.CONSOLE and proto ~= "laptop" then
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
    clear_snapshot_telemetry(snap)
    say(actor, MESSAGE .. "unreachable")
    refresh(console)
end

-- The candidate list and network online status follow the forest.
function gas_turbine_console.on_directory_changed(): ()
    local keys: { string } = {}
    for key in watches do
        keys[#keys + 1] = key
    end
    for _, key in keys do
        local watch = watches[key]
        if watch == nil then
            continue
        end
        if not watch.console.alive then
            watches[key] = nil
        else
            local link = sim.link_state(watch.console)
            local network_online = link ~= nil and not link.suspended and link.parent ~= nil
            if not network_online then
                clear_snapshot_telemetry(watch.regular)
                clear_snapshot_telemetry(watch.silicon)
            end
            refresh(watch.console)
            if network_online and watches[key] ~= nil and selected(watch.console) ~= nil then
                if watch.source_mode == "embedded" then
                    if watch.regular.status == nil and not watch.regular.revoked then
                        request(watch.console, "status", nil)
                    end
                else
                    local regular_reader: Handle? = nil
                    local silicon_reader: Handle? = nil
                    for _, reader in watch.readers do
                        if reader.alive then
                            if connected_clients.actor_is_silicon(reader) then
                                if silicon_reader == nil then
                                    silicon_reader = reader
                                end
                            elseif regular_reader == nil then
                                regular_reader = reader
                            end
                        end
                    end
                    if
                        regular_reader ~= nil
                        and watch.regular.status == nil
                        and not watch.regular.revoked
                    then
                        request(watch.console, "status", { actor = regular_reader })
                    end
                    if silicon_reader ~= nil and watch.silicon.status == nil then
                        request(watch.console, "status", { actor = silicon_reader })
                    end
                end
            end
        end
    end
end

-- `interaction.use` on `turbine_computer`: an empty hand opens a powered console.
function gas_turbine_console.use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    if ev.implement ~= nil then
        return { replaced = false }
    end
    if not sim.is_powered(ev.subject) then
        return true
    end
    open_embedded(ev.subject, ev.actor)
    return true
end

-- `interaction.act` on either the embedded console (`turbine`) or a remote
-- laptop app (`app.gas_turbine_control`).
function gas_turbine_console.act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.channel ~= CHANNEL and ev.channel ~= REMOTE_CHANNEL then
        return { replaced = false }
    end
    local console, actor = ev.subject, ev.actor
    if ev.channel == REMOTE_CHANNEL then
        local allowed, refusal_key =
            embedded_system.check_remote_channel(console, actor, REMOTE_CHANNEL)
        if not allowed then
            ui.close_all({ owner = console, viewer = actor, channel = REMOTE_CHANNEL })
            gas_turbine_console.on_remote_close(console, actor)
            if refusal_key ~= nil then
                say(actor, refusal_key)
            end
            return true
        end
    end
    local watch = watch_reader(console, actor)
    local snap = snapshot_for(watch, actor)
    if ev.action == "select" then
        local wanted = ev.value
        local silicon = is_silicon_viewer(watch, actor)
        for _, row in candidates(console, silicon) do
            if row.mac == wanted then
                sim.field.set({
                    entity = console,
                    key = gas_turbine_console.TARGET,
                    value = wanted,
                })
                reset_snapshot(watch.regular)
                reset_snapshot(watch.silicon)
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
    if ev.action == "toggle_power" then
        local status = snap.status
        if status == nil or snap.status_mac ~= selected(console) then
            request(console, "connect", { actor = actor })
            return true
        end
        request(console, if status.active then "stop" else "start", { actor = actor })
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

return gas_turbine_console
