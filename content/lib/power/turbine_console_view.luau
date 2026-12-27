-- View model, candidate formatting, history merging, and service request
-- builders for the turbine control console and remote laptop app.

local connected_clients = require("@lib/connected_clients")
local device_networking = require("@lib/device_networking")
local turbine_service = require("@lib/power/turbine_service")

local turbine_console_view = {}

export type SourceMode = "embedded" | "remote_app"

export type RequestOptions = {
    intake: number?,
    client_mac: string?,
    actor: Handle?,
}

export type SessionSnapshot = {
    status: turbine_service.Status?,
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

-- Viewer-independent values shared only during one synchronous refresh.
export type RefreshCache = device_networking.NetworkSnapshotCache & {
    regular: { turbine_service.Candidate }?,
    silicon: { turbine_service.Candidate }?,
    device_history: { connected_clients.HistoryEntry }?,
}

export type Watch = {
    console: Handle,
    source_mode: SourceMode,
    channel: string,
    readers: { [string]: Handle },
    reader_gen: { [string]: number },
    regular: SessionSnapshot,
    silicon: SessionSnapshot,
}

function turbine_console_view.new_snapshot(): SessionSnapshot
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

function turbine_console_view.clear_snapshot_telemetry(snap: SessionSnapshot): ()
    snap.status = nil
    snap.status_mac = nil
    snap.clients = nil
    snap.history = nil
    snap.privileged = false
end

function turbine_console_view.reset_snapshot(snap: SessionSnapshot): ()
    turbine_console_view.clear_snapshot_telemetry(snap)
    snap.revoked = false
    snap.pending_op = nil
    snap.pending_actor = nil
    snap.pending_since = 0
    snap.status_pending_since = 0
end

function turbine_console_view.default_auto_discover(watch: Watch): boolean
    return watch.source_mode == "remote_app"
end

function turbine_console_view.is_silicon_viewer(watch: Watch, viewer: Handle?): boolean
    return watch.source_mode == "remote_app" and connected_clients.actor_is_silicon(viewer)
end

function turbine_console_view.snapshot_for(watch: Watch, viewer: Handle?): SessionSnapshot
    return if turbine_console_view.is_silicon_viewer(watch, viewer)
        then watch.silicon
        else watch.regular
end

-- The candidates as the window spells them: duplicate names carry their MAC.
function turbine_console_view.candidates(
    console: Handle,
    network_wide: boolean,
    link_sample: turbine_service.CandidateLinkSample?
): { turbine_service.Candidate }
    local rows = turbine_service.candidates(console, network_wide, link_sample)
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

local function candidate_rows(
    console: Handle,
    network_wide: boolean,
    cache: RefreshCache?
): { turbine_service.Candidate }
    if cache == nil then
        return turbine_console_view.candidates(console, network_wide)
    end
    local rows = if network_wide then cache.silicon else cache.regular
    if rows ~= nil then
        return rows
    end
    local link_sample: turbine_service.CandidateLinkSample? = if cache.network_auto_discover ~= nil
        then { subject = console, link = cache.network_link }
        else nil
    rows = turbine_console_view.candidates(console, network_wide, link_sample)
    if network_wide then
        cache.silicon = rows
    else
        cache.regular = rows
    end
    return rows
end

local function device_history_rows(
    console: Handle,
    cache: RefreshCache?
): { connected_clients.HistoryEntry }
    if cache == nil then
        return connected_clients.list_history(console)
    end
    -- An empty history is a completed snapshot. Only nil means unread.
    local rows = cache.device_history
    if rows ~= nil then
        return rows
    end
    rows = connected_clients.list_history(console)
    cache.device_history = rows
    return rows
end

-- Merge rotor audit history and local device network logs ascending by tick,
-- retaining the most recent `MAX_HISTORY` entries deterministically.
function turbine_console_view.merge_history(
    rotor_history: { connected_clients.HistoryEntry }?,
    device_history: { connected_clients.HistoryEntry }
): { connected_clients.HistoryEntry }
    if rotor_history == nil or #rotor_history == 0 then
        return device_history
    end
    if #device_history == 0 then
        return rotor_history
    end
    local merged: { connected_clients.HistoryEntry } = {}
    local ri = 1
    local di = 1
    local rlen = #rotor_history
    local dlen = #device_history
    while ri <= rlen and di <= dlen do
        local r = rotor_history[ri]
        local d = device_history[di]
        if d.tick <= r.tick then
            merged[#merged + 1] = d
            di += 1
        else
            merged[#merged + 1] = r
            ri += 1
        end
    end
    while di <= dlen do
        merged[#merged + 1] = device_history[di]
        di += 1
    end
    while ri <= rlen do
        merged[#merged + 1] = rotor_history[ri]
        ri += 1
    end
    local limit = connected_clients.MAX_HISTORY
    if #merged <= limit then
        return merged
    end
    local trimmed: { connected_clients.HistoryEntry } = {}
    local start_index = #merged - limit + 1
    for i = start_index, #merged do
        trimmed[#trimmed + 1] = merged[i]
    end
    return trimmed
end

-- Build the plain-data UI view for one viewer of a console or remote app.
function turbine_console_view.view(
    console: Handle,
    watch: Watch,
    target: string?,
    viewer: Handle,
    refresh_cache: RefreshCache?
): { [string]: unknown }
    local network = device_networking.snapshot(
        console,
        viewer,
        turbine_console_view.default_auto_discover(watch),
        refresh_cache
    )
    local network_online = network.online
    local silicon = turbine_console_view.is_silicon_viewer(watch, viewer)
    local snap = if silicon then watch.silicon else watch.regular
    local rows: { { mac: string, name: string, selected: boolean } } = {}
    local available = false
    for _, row in candidate_rows(console, silicon, refresh_cache) do
        local mine = row.mac == target
        available = available or mine
        rows[#rows + 1] = { mac = row.mac, name = row.name, selected = mine }
    end
    local device_history = device_history_rows(console, refresh_cache)
    local out: { [string]: unknown } = {
        kind = "turbine",
        source_mode = watch.source_mode,
        network_online = network_online,
        revoked = snap.revoked,
        self_mac = network.mac,
        privileged = false,
        linked = target ~= nil,
        selected = target,
        available = available,
        candidates = rows,
        connected = false,
        network = network,
        history = device_history,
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
            out.privileged = true
            out.clients = snap.clients or {}
            out.history = turbine_console_view.merge_history(snap.history, device_history)
        end
    end
    return out
end

-- Build the addressed `turbine.control` service request payload for `op`.
function turbine_console_view.build_request_payload(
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
        payload.client_name = console.name or "turbine control computer"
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

return turbine_console_view
