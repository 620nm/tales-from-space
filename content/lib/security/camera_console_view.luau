-- View builder and shared state types for the security camera console and
-- downloadable `camera_monitor.app` laptop client.

local camera_network = require("@lib/security/camera_network")
local connected_clients = require("@lib/connected_clients")
local device_networking = require("@lib/device_networking")

local camera_console_view = {}

export type SourceMode = "embedded" | "remote_app"
export type SwitchName = "color" | "sound" | "visible_chat" | "inspect" | "context_menu"
export type CameraChoice = { mac: string, name: string }

export type PaneState = {
    pane_id: number,
    key: string,
    mac: string?,
    label: string?,
    camera: Handle?,
    color: boolean,
    sound: boolean,
    visible_chat: boolean,
    inspect: boolean,
    context_menu: boolean,
}

export type ReaderSession = {
    viewer: Handle,
    participant: Player?,
    gen: number,
    next_pane_id: number,
    panes: { PaneState },
}

export type Watch = {
    console: Handle,
    console_seq: number,
    source_mode: SourceMode,
    channel: string,
    max_panes: number,
    allow_fullscreen: boolean,
    readers: { [string]: ReaderSession },
    history: { connected_clients.HistoryEntry },
    clients: { [string]: connected_clients.ClientRecord },
}

camera_console_view.SWITCH_NAMES = table.freeze({
    color = true,
    sound = true,
    visible_chat = true,
    inspect = true,
    context_menu = true,
})

function camera_console_view.default_auto_discover(watch: Watch): boolean
    return true
end

function camera_console_view.new_pane(watch: Watch, session: ReaderSession): PaneState
    session.next_pane_id += 1
    local pane_id = session.next_pane_id
    return {
        pane_id = pane_id,
        key = "sc/" .. tostring(watch.console_seq) .. "/" .. tostring(session.gen) .. "/" .. tostring(pane_id),
        mac = nil,
        label = nil,
        camera = nil,
        color = true,
        sound = false,
        visible_chat = true,
        inspect = true,
        context_menu = true,
    }
end

function camera_console_view.project_camera_choices(
    options: { camera_network.CameraEntry }
): { CameraChoice }
    local choices: { CameraChoice } = {}
    for _, row in options do
        choices[#choices + 1] = { mac = row.mac, name = row.name }
    end
    return choices
end

function camera_console_view.project_clients(
    watch: Watch,
    remote_clients: { connected_clients.ClientRecord }?
): { connected_clients.ClientRecord }
    local client_rows: { connected_clients.ClientRecord } = {}
    for _, row in watch.clients do
        client_rows[#client_rows + 1] = row
    end
    if remote_clients ~= nil then
        for _, row in remote_clients do
            client_rows[#client_rows + 1] = row
        end
    end
    table.sort(client_rows, function(a: connected_clients.ClientRecord, b: connected_clients.ClientRecord)
        if a.mac ~= b.mac then
            return a.mac < b.mac
        end
        return a.connected_tick < b.connected_tick
    end)
    return client_rows
end

function camera_console_view.view(
    console: Handle,
    watch: Watch,
    session: ReaderSession,
    cameras: { CameraChoice },
    embedded_clients: { connected_clients.ClientRecord }?,
    network_cache: device_networking.NetworkSnapshotCache?
): { [string]: unknown }
    local network = device_networking.snapshot(
        console,
        session.viewer,
        camera_console_view.default_auto_discover(watch),
        network_cache
    )
    local panes: { { [string]: unknown } } = {}
    for _, pane in session.panes do
        panes[#panes + 1] = {
            pane_id = pane.pane_id,
            key = pane.key,
            mac = pane.mac,
            label = pane.label,
            online = pane.camera ~= nil and camera_network.is_feed_live(pane.camera),
            color = pane.color,
            sound = pane.sound,
            visible_chat = pane.visible_chat,
            inspect = pane.inspect,
            context_menu = pane.context_menu,
        }
    end
    local privileged = watch.source_mode == "embedded"
        or connected_clients.actor_is_silicon(session.viewer)
    local client_rows: { connected_clients.ClientRecord }? = nil
    if privileged then
        client_rows = if watch.source_mode == "embedded" and embedded_clients ~= nil
            then embedded_clients
            else camera_console_view.project_clients(watch, nil)
    end
    return {
        kind = "camera_monitor",
        source_mode = watch.source_mode,
        network_online = network.online,
        self_mac = network.mac,
        privileged = privileged,
        max_panes = watch.max_panes,
        allow_fullscreen = watch.allow_fullscreen,
        cameras = cameras,
        panes = panes,
        network = network,
        clients = client_rows,
        history = if privileged then watch.history else nil,
    }
end

return camera_console_view
