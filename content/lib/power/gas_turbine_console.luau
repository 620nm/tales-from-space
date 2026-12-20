-- The gas turbine control window for both local `turbine_computer` consoles
-- (embedded system, operating as `root` with no ID required) and remote
-- `laptop` `.app` windows (`app.gas_turbine_control`, operating as the
-- authenticated user or silicon over the device network). Replies are cached
-- per owning device and refreshed every 2 s while a reader stays in reach.

local actor_context = require("@lib/closets/actor_context")
local connected_clients = require("@lib/connected_clients")
local gas_turbine = require("@lib/power/gas_turbine")
local gas_turbine_service = require("@lib/power/gas_turbine_service")
local laptop_apps = require("@lib/laptop_apps")
local record_lib = require("@lib/power/gas_turbine_record")

local gas_turbine_console = {}

local CHANNEL = "turbine"
local REMOTE_CHANNEL = "app.gas_turbine_control"
local PRESENTATION = "power/turbine"
local ACTIONS: { [string]: number } = {
    toggle_power = 0,
    regulate = 16,
    select = 32,
    disconnect_client = 32,
}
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

export type SourceMode = "embedded" | "remote_app"

type RequestOptions = {
    intake: number?,
    client_mac: string?,
    actor: Handle?,
}

type Watch = {
    console: Handle,
    source_mode: SourceMode,
    channel: string,
    readers: { [string]: Handle },
    last_actor: Handle?,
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

local watches: { [string]: Watch } = {}

-- Every key this module sends, for the roster file to define.
function gas_turbine_console.message_keys(): { string }
    return {
        MESSAGE .. "unlinked",
        MESSAGE .. "unreachable",
        MESSAGE .. "revoked",
        MESSAGE .. "unauthorized",
    }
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
            privileged = false,
            revoked = false,
            pending_since = 0,
            status_pending_since = 0,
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

local function is_silicon_session(watch: Watch, actor: Handle?): boolean
    local subject = actor or watch.last_actor
    return connected_clients.actor_is_silicon(subject)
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

local function view(console: Handle): { [string]: unknown }
    local watch = slot(console)
    local target = selected(console)
    local link = sim.link_state(console)
    local network_online = link ~= nil and not link.suspended and link.parent ~= nil
    local silicon = is_silicon_session(watch, nil)
    local network_wide = watch.source_mode == "remote_app" and silicon
    local rows: { { mac: string, name: string, selected: boolean } } = {}
    local available = false
    for _, row in candidates(console, network_wide) do
        local mine = row.mac == target
        available = available or mine
        rows[#rows + 1] = { mac = row.mac, name = row.name, selected = mine }
    end
    local out: { [string]: unknown } = {
        kind = "turbine",
        source_mode = watch.source_mode,
        network_online = network_online,
        revoked = watch.revoked,
        self_mac = if link ~= nil then link.mac else nil,
        privileged = watch.privileged and not watch.revoked,
        linked = target ~= nil,
        selected = target,
        available = available,
        candidates = rows,
        connected = false,
    }
    local status = watch.status
    if
        status ~= nil
        and target ~= nil
        and watch.status_mac == target
        and available
        and not watch.revoked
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
        if watch.privileged then
            out.clients = watch.clients or {}
            out.history = watch.history or {}
        end
    end
    return out
end

local function refresh(console: Handle): ()
    local watch = slot(console)
    ui.update_all({
        owner = console,
        channel = watch.channel,
        view = view(console),
        actions = ACTIONS,
    })
end

local function build_request_payload(
    console: Handle,
    watch: Watch,
    op: string,
    opts: RequestOptions?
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
        local actor = if opts ~= nil and opts.actor ~= nil then opts.actor else watch.last_actor
        local silicon = connected_clients.actor_is_silicon(actor)
        payload.client_kind = if silicon then "silicon" else "laptop"
        payload.client_name = console.name or "laptop"
        payload.actor_kind = if silicon then "silicon" else "user"
        payload.actor_name = connected_clients.resolve_actor_name(actor, console)
    end
    return payload
end

-- Send one operation at the linked rotor. A status poll and one reader order
-- may stand at once; an order's reply carries status too.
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
    local now = sim.tick()
    local is_poll = op == "status"
    if is_poll then
        if
            (
                watch.status_pending_since > 0
                and now - watch.status_pending_since <= sim.ticks(PENDING_SECONDS)
            )
            or (
                watch.pending_op ~= nil
                and now - watch.pending_since <= sim.ticks(PENDING_SECONDS)
            )
        then
            return false
        end
        watch.status_pending_since = now
    else
        if watch.pending_op ~= nil and now - watch.pending_since <= sim.ticks(PENDING_SECONDS) then
            return false
        end
        watch.pending_op = op
        watch.pending_actor = if opts ~= nil then opts.actor else nil
        watch.pending_since = now
    end
    sim.link.send({
        subject = console,
        to = target,
        service = gas_turbine_service.SERVICE,
        payload = build_request_payload(console, watch, op, opts),
        request = true,
    })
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
    end
    return actor_context.adjacent(reader, watch.console)
end

local function prune(watch: Watch): boolean
    local any = false
    for key, reader in watch.readers do
        if reader_in_reach(watch, reader) then
            any = true
        else
            watch.readers[key] = nil
        end
    end
    return any
end

local function watch_reader(console: Handle, reader: Handle): Watch
    local current = slot(console)
    current.readers[tostring(reader)] = reader
    current.last_actor = reader
    sim.tag.add({ entity = console, tag = gas_turbine_console.WATCH_TAG })
    return current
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
        elseif current == nil or not prune(current) then
            watches[key] = nil
            sim.tag.remove({ entity = console, tag = gas_turbine_console.WATCH_TAG })
        elseif selected(console) ~= nil then
            if not request(console, "status") then
                refresh(console)
            end
        else
            refresh(console)
        end
    end
end

local function open_embedded(console: Handle, reader: Handle): ()
    local watch = watch_reader(console, reader)
    watch.source_mode = "embedded"
    watch.channel = CHANNEL
    ui.open({
        viewer = reader,
        owner = console,
        channel = CHANNEL,
        view = view(console),
        actions = ACTIONS,
        presentation_key = PRESENTATION,
    })
    request(console, "connect", { actor = reader })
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
    watch.revoked = false
    if manifest.target_mac ~= nil and manifest.target_mac ~= "" then
        local current_target = selected(laptop)
        if current_target ~= manifest.target_mac then
            sim.field.set({
                entity = laptop,
                key = gas_turbine_console.TARGET,
                value = manifest.target_mac,
            })
            watch.status = nil
            watch.status_mac = nil
            watch.clients = nil
            watch.history = nil
            watch.privileged = false
        end
    end
    ui.open({
        viewer = actor,
        owner = laptop,
        channel = REMOTE_CHANNEL,
        view = view(laptop),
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
    if rotor ~= nil and rotor.alive then
        connected_clients.clear_revocation(rotor, laptop_mac)
    end
    for _, watch in watches do
        if watch.console.alive then
            local link = sim.link_state(watch.console)
            if link ~= nil and link.mac == laptop_mac then
                watch.revoked = false
                refresh(watch.console)
            end
        end
    end
end

local function say(actor: Handle?, key: string): ()
    if actor ~= nil and actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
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
    local watch = slot(console)
    local reply = gas_turbine_service.sanitize_reply(ev.payload)
    if reply == nil then
        watch.status, watch.status_mac = nil, nil
        watch.clients, watch.history = nil, nil
        watch.privileged = false
        watch.pending_actor, watch.pending_op = nil, nil
        watch.status_pending_since = 0
        refresh(console)
        return
    end
    if reply.op == "status" then
        watch.status_pending_since = 0
    end
    local actor: Handle? = nil
    if watch.pending_op == reply.op then
        actor = watch.pending_actor
        watch.pending_actor, watch.pending_op = nil, nil
    end
    if reply.revoked == true or reply.reason == "revoked" then
        watch.revoked = true
        watch.status, watch.status_mac = nil, nil
        watch.clients, watch.history = nil, nil
        watch.privileged = false
        if actor ~= nil and reply.op ~= "status" then
            say(actor, MESSAGE .. "revoked")
        end
        refresh(console)
        return
    end
    watch.revoked = false
    watch.status = reply.status
    watch.status_mac = if reply.status ~= nil then ev.from else nil
    watch.privileged = reply.privileged == true
    watch.clients = if watch.privileged then reply.clients else nil
    watch.history = if watch.privileged then reply.history else nil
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
    local ordered = watch.pending_op ~= nil and watch.status_pending_since == 0
    local actor = if ordered then watch.pending_actor else nil
    watch.pending_actor, watch.pending_op = nil, nil
    watch.status_pending_since = 0
    watch.status, watch.status_mac = nil, nil
    watch.clients, watch.history = nil, nil
    watch.privileged = false
    say(actor, MESSAGE .. "unreachable")
    refresh(console)
end

-- The candidate list and network online status follow the forest.
function gas_turbine_console.on_directory_changed(): ()
    for key, watch in watches do
        if not watch.console.alive then
            watches[key] = nil
        else
            local link = sim.link_state(watch.console)
            local network_online = link ~= nil and not link.suspended and link.parent ~= nil
            if not network_online then
                watch.status, watch.status_mac = nil, nil
                watch.clients, watch.history = nil, nil
                watch.privileged = false
            end
            refresh(watch.console)
            if
                network_online
                and watch.status == nil
                and not watch.revoked
                and selected(watch.console) ~= nil
            then
                request(watch.console, "status")
            end
        end
    end
end

-- `interaction.use` on `turbine_computer`: an empty hand opens it directly.
function gas_turbine_console.use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    if ev.implement ~= nil then
        return { replaced = false }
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
    if ev.channel == REMOTE_CHANNEL and console.state ~= "on" then
        return true
    end
    local watch = slot(console)
    watch.last_actor = actor
    if ev.action == "select" then
        local wanted = ev.value
        local silicon = is_silicon_session(watch, actor)
        local network_wide = watch.source_mode == "remote_app" and silicon
        for _, row in candidates(console, network_wide) do
            if row.mac == wanted then
                sim.field.set({
                    entity = console,
                    key = gas_turbine_console.TARGET,
                    value = wanted,
                })
                watch.status, watch.status_mac = nil, nil
                watch.clients, watch.history = nil, nil
                watch.privileged = false
                watch.revoked = false
                watch.pending_actor, watch.pending_op = nil, nil
                watch.status_pending_since = 0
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
        local status = watch.status
        if status == nil or watch.status_mac ~= selected(console) then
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
