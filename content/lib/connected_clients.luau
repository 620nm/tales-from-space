-- Shareable connected-clients roster, revocation list, and bounded audit
-- history stored directly on any controlled device entity. Usable by gas
-- turbines, airlocks, atmos controllers, power monitors, or any future
-- device with embedded-console, laptop-app, or silicon remote control.

local connected_clients = {}

export type ClientKind = "embedded" | "laptop" | "silicon"
export type ActorKind = "root" | "user" | "silicon"

export type ClientRecord = {
    mac: string,
    name: string,
    kind: ClientKind,
    user_name: string?,
    connected_tick: number,
}

export type HistoryEntry = {
    tick: number,
    actor_kind: ActorKind,
    actor_name: string?,
    source_mac: string?,
    source_name: string?,
    action: string,
    detail: string?,
}

export type AuditInput = {
    actor_kind: ActorKind,
    actor_name: string?,
    source_mac: string?,
    source_name: string?,
    action: string,
    detail: string?,
}

connected_clients.CLIENTS_FIELD = "lunatic/tfs:device_clients"
connected_clients.REVOKED_FIELD = "lunatic/tfs:device_revoked"
connected_clients.HISTORY_FIELD = "lunatic/tfs:device_history"
connected_clients.SILICON_TAG = "lunatic/tfs:silicon"
connected_clients.MAX_CLIENTS = 16
connected_clients.MAX_REVOKED = 32
connected_clients.MAX_HISTORY = 32

local MAX_MAC_BYTES = 32
local MAX_TEXT_BYTES = 64

local VALID_CLIENT_KINDS: { [string]: boolean } = {
    embedded = true,
    laptop = true,
    silicon = true,
}
table.freeze(VALID_CLIENT_KINDS)

local VALID_ACTOR_KINDS: { [string]: boolean } = {
    root = true,
    user = true,
    silicon = true,
}
table.freeze(VALID_ACTOR_KINDS)

local registered = false

local function truncate(value: string?, max_bytes: number): string?
    if value == nil or value == "" then
        return nil
    end
    if #value <= max_bytes then
        return value
    end
    return string.sub(value, 1, max_bytes)
end

local function is_generic_card_name(name: string): boolean
    return string.sub(name, -7) == "ID card"
end

local function read_clients_raw(device: Handle): { ClientRecord }
    local stored = sim.field.get(device, connected_clients.CLIENTS_FIELD)
    local out: { ClientRecord } = {}
    if type(stored) ~= "table" then
        return out
    end
    for _, row in stored :: { unknown } do
        if type(row) == "table" then
            local rec = row :: { [string]: unknown }
            if
                type(rec.mac) == "string"
                and type(rec.name) == "string"
                and type(rec.kind) == "string"
                and VALID_CLIENT_KINDS[rec.kind]
                and type(rec.connected_tick) == "number"
            then
                local user_name: string? = if type(rec.user_name) == "string" and rec.user_name ~= ""
                    then rec.user_name
                    else nil
                out[#out + 1] = {
                    mac = rec.mac,
                    name = rec.name,
                    kind = rec.kind :: ClientKind,
                    user_name = user_name,
                    connected_tick = rec.connected_tick,
                }
            end
        end
    end
    return out
end

local function read_revoked_raw(device: Handle): { string }
    local stored = sim.field.get(device, connected_clients.REVOKED_FIELD)
    local out: { string } = {}
    if type(stored) ~= "table" then
        return out
    end
    for _, mac in stored :: { unknown } do
        if type(mac) == "string" and mac ~= "" then
            out[#out + 1] = mac
        end
    end
    return out
end

local function read_history_raw(device: Handle): { HistoryEntry }
    local stored = sim.field.get(device, connected_clients.HISTORY_FIELD)
    local out: { HistoryEntry } = {}
    if type(stored) ~= "table" then
        return out
    end
    for _, row in stored :: { unknown } do
        if type(row) == "table" then
            local rec = row :: { [string]: unknown }
            if
                type(rec.tick) == "number"
                and type(rec.actor_kind) == "string"
                and VALID_ACTOR_KINDS[rec.actor_kind]
                and type(rec.action) == "string"
            then
                out[#out + 1] = {
                    tick = rec.tick,
                    actor_kind = rec.actor_kind :: ActorKind,
                    actor_name = if type(rec.actor_name) == "string" and rec.actor_name ~= ""
                        then rec.actor_name
                        else nil,
                    source_mac = if type(rec.source_mac) == "string" and rec.source_mac ~= ""
                        then rec.source_mac
                        else nil,
                    source_name = if type(rec.source_name) == "string" and rec.source_name ~= ""
                        then rec.source_name
                        else nil,
                    action = rec.action,
                    detail = if type(rec.detail) == "string" and rec.detail ~= ""
                        then rec.detail
                        else nil,
                }
            end
        end
    end
    return out
end

-- Define the shared entity fields and silicon tag once from a roster file.
function connected_clients.register(): ()
    if registered then
        return
    end
    registered = true
    sim.define("tag", connected_clients.SILICON_TAG, {})
    sim.define("entity_field", connected_clients.CLIENTS_FIELD, {
        schema = {
            kind = "list",
            max_len = connected_clients.MAX_CLIENTS,
            item = {
                kind = "record",
                fields = {
                    mac = { kind = "str", max_bytes = MAX_MAC_BYTES },
                    name = { kind = "str", max_bytes = MAX_TEXT_BYTES },
                    kind = { kind = "enum", values = { "embedded", "laptop", "silicon" } },
                    user_name = { kind = "str", optional = true, max_bytes = MAX_TEXT_BYTES },
                    connected_tick = "int",
                },
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", connected_clients.REVOKED_FIELD, {
        schema = {
            kind = "list",
            max_len = connected_clients.MAX_REVOKED,
            item = { kind = "str", max_bytes = MAX_MAC_BYTES },
        },
        replicate = "server",
    })
    sim.define("entity_field", connected_clients.HISTORY_FIELD, {
        schema = {
            kind = "list",
            max_len = connected_clients.MAX_HISTORY,
            item = {
                kind = "record",
                fields = {
                    tick = "int",
                    actor_kind = { kind = "enum", values = { "root", "user", "silicon" } },
                    actor_name = { kind = "str", optional = true, max_bytes = MAX_TEXT_BYTES },
                    source_mac = { kind = "str", optional = true, max_bytes = MAX_MAC_BYTES },
                    source_name = { kind = "str", optional = true, max_bytes = MAX_TEXT_BYTES },
                    action = { kind = "str", max_bytes = MAX_TEXT_BYTES },
                    detail = { kind = "str", optional = true, max_bytes = MAX_TEXT_BYTES },
                },
            },
        },
        replicate = "server",
    })
end

function connected_clients.is_valid_client_kind(value: unknown): boolean
    return type(value) == "string" and VALID_CLIENT_KINDS[value] == true
end

function connected_clients.is_valid_actor_kind(value: unknown): boolean
    return type(value) == "string" and VALID_ACTOR_KINDS[value] == true
end

-- Whether `actor` is a silicon unit with network-wide privileged access.
function connected_clients.actor_is_silicon(actor: Handle?): boolean
    if actor == nil or not actor.alive then
        return false
    end
    return sim.tag.has({ entity = actor, tag = connected_clients.SILICON_TAG })
        or sim.tag.has({ entity = actor, tag = "silicon" })
end

-- Resolve the authenticated user name for laptop or silicon attribution:
-- named ID card in the device's `card` slot, actor's mind/body name, or
-- fallback to the seated/worn/held ID card's name.
function connected_clients.resolve_actor_name(actor: Handle?, device: Handle?): string?
    if actor ~= nil and actor.alive and connected_clients.actor_is_silicon(actor) then
        local mind = actor.mind
        local silicon_name = if mind ~= nil and mind.name ~= "" then mind.name else actor.name
        return truncate(silicon_name, MAX_TEXT_BYTES)
    end
    local seated_card: Handle? = if device ~= nil and device.alive
        then device:item_slot("card")
        else nil
    if seated_card ~= nil and seated_card.alive then
        local card_name = seated_card.name
        if card_name ~= nil and card_name ~= "" and not is_generic_card_name(card_name) then
            return truncate(card_name, MAX_TEXT_BYTES)
        end
    end
    if actor ~= nil and actor.alive then
        local mind = actor.mind
        if mind ~= nil and mind.name ~= "" then
            return truncate(mind.name, MAX_TEXT_BYTES)
        end
        if actor.name ~= nil and actor.name ~= "" then
            return truncate(actor.name, MAX_TEXT_BYTES)
        end
    end
    if seated_card ~= nil and seated_card.alive and seated_card.name ~= nil then
        return truncate(seated_card.name, MAX_TEXT_BYTES)
    end
    if actor ~= nil and actor.alive then
        local rows = sim.inventory(actor, { nested = false })
        for i = 1, #rows do
            local row = rows[i]
            local place = row.location
            if
                (place.kind == "worn" and place.equipment_slot == "id")
                or place.kind == "hand"
            then
                local item = row.item
                if item.name ~= nil and item.name ~= "" then
                    return truncate(item.name, MAX_TEXT_BYTES)
                end
            end
        end
    end
    return nil
end

function connected_clients.list_clients(device: Handle): { ClientRecord }
    return read_clients_raw(device)
end

function connected_clients.list_revoked(device: Handle): { string }
    return read_revoked_raw(device)
end

function connected_clients.list_history(device: Handle): { HistoryEntry }
    return read_history_raw(device)
end

function connected_clients.is_revoked(device: Handle, mac: string): boolean
    for _, blocked in read_revoked_raw(device) do
        if blocked == mac then
            return true
        end
    end
    return false
end

function connected_clients.clear_revocation(device: Handle, mac: string): boolean
    local current = read_revoked_raw(device)
    local kept: { string } = {}
    local removed = false
    for _, blocked in current do
        if blocked == mac then
            removed = true
        else
            kept[#kept + 1] = blocked
        end
    end
    if removed then
        sim.field.set({
            entity = device,
            key = connected_clients.REVOKED_FIELD,
            value = kept,
        })
    end
    return removed
end

-- Privileged access (view clients, disconnect clients, view audit history):
-- embedded system on same hub, non-revoked laptop on same hub, or silicon.
function connected_clients.has_privileged_access(
    device: Handle,
    client_kind: ClientKind?,
    client_mac: string?,
    on_same_hub: boolean
): boolean
    if client_kind == "silicon" then
        return true
    end
    if not on_same_hub then
        return false
    end
    if client_kind == "embedded" then
        return true
    end
    if client_kind == "laptop" and client_mac ~= nil and client_mac ~= "" then
        return not connected_clients.is_revoked(device, client_mac)
    end
    return false
end

-- Record or refresh a connected client on `device`. Refuses revoked laptops.
-- Third return value reports whether the client MAC was newly added.
function connected_clients.touch_client(
    device: Handle,
    mac: string,
    name: string,
    kind: ClientKind,
    user_name: string?
): (boolean, string?, boolean?)
    local clean_mac = truncate(mac, MAX_MAC_BYTES)
    if clean_mac == nil then
        return false, "bad_request", nil
    end
    if kind == "laptop" and connected_clients.is_revoked(device, clean_mac) then
        return false, "revoked", nil
    end
    local clean_name = truncate(name, MAX_TEXT_BYTES) or clean_mac
    local clean_user = if kind == "embedded" then nil else truncate(user_name, MAX_TEXT_BYTES)
    local clients = read_clients_raw(device)
    local updated = false
    for _, entry in clients do
        if entry.mac == clean_mac then
            entry.name = clean_name
            entry.kind = kind
            entry.user_name = clean_user
            updated = true
            break
        end
    end
    if not updated then
        if #clients >= connected_clients.MAX_CLIENTS then
            local trimmed: { ClientRecord } = {}
            for i = 2, #clients do
                trimmed[#trimmed + 1] = clients[i]
            end
            clients = trimmed
        end
        clients[#clients + 1] = {
            mac = clean_mac,
            name = clean_name,
            kind = kind,
            user_name = clean_user,
            connected_tick = sim.tick(),
        }
    end
    sim.field.set({
        entity = device,
        key = connected_clients.CLIENTS_FIELD,
        value = clients,
    })
    return true, nil, not updated
end

-- Record one state-changing audit entry in the bounded history ring buffer.
function connected_clients.record_change(device: Handle, input: AuditInput): ()
    local action = truncate(input.action, MAX_TEXT_BYTES)
    if action == nil then
        return
    end
    local history = read_history_raw(device)
    if #history >= connected_clients.MAX_HISTORY then
        local trimmed: { HistoryEntry } = {}
        local start_index = #history - connected_clients.MAX_HISTORY + 2
        for i = start_index, #history do
            trimmed[#trimmed + 1] = history[i]
        end
        history = trimmed
    end
    history[#history + 1] = {
        tick = sim.tick(),
        actor_kind = input.actor_kind,
        actor_name = if input.actor_kind == "root"
            then nil
            else truncate(input.actor_name, MAX_TEXT_BYTES),
        source_mac = truncate(input.source_mac, MAX_MAC_BYTES),
        source_name = truncate(input.source_name, MAX_TEXT_BYTES),
        action = action,
        detail = truncate(input.detail, MAX_TEXT_BYTES),
    }
    sim.field.set({
        entity = device,
        key = connected_clients.HISTORY_FIELD,
        value = history,
    })
end

-- Remove `target_mac` from connected clients and add it to the revoked list.
function connected_clients.disconnect_client(
    device: Handle,
    target_mac: string,
    audit: AuditInput?
): boolean
    local clean_mac = truncate(target_mac, MAX_MAC_BYTES)
    if clean_mac == nil then
        return false
    end
    local clients = read_clients_raw(device)
    local kept_clients: { ClientRecord } = {}
    local was_connected = false
    for _, entry in clients do
        if entry.mac == clean_mac then
            was_connected = true
        else
            kept_clients[#kept_clients + 1] = entry
        end
    end
    if was_connected then
        sim.field.set({
            entity = device,
            key = connected_clients.CLIENTS_FIELD,
            value = kept_clients,
        })
    end
    local revoked = read_revoked_raw(device)
    local already_revoked = false
    for _, blocked in revoked do
        if blocked == clean_mac then
            already_revoked = true
            break
        end
    end
    if not already_revoked then
        if #revoked >= connected_clients.MAX_REVOKED then
            local trimmed: { string } = {}
            for i = 2, #revoked do
                trimmed[#trimmed + 1] = revoked[i]
            end
            revoked = trimmed
        end
        revoked[#revoked + 1] = clean_mac
        sim.field.set({
            entity = device,
            key = connected_clients.REVOKED_FIELD,
            value = revoked,
        })
    end
    if audit ~= nil and (was_connected or not already_revoked) then
        connected_clients.record_change(device, audit)
    end
    return was_connected or not already_revoked
end

return connected_clients
