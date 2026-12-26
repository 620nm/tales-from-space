-- Shared endpoint device-network discovery, manual join/disconnect,
-- auto-discover preference, and audit logging for any endpoint device
-- (`laptop`, `turbine_computer`, or future networked devices).

local connected_clients = require("@lib/connected_clients")

local device_networking = {}

export type HubRow = {
    mac: string,
    name: string,
    distance: number,
    online: boolean,
    rooted: boolean,
    locked: boolean,
    connected: boolean,
    available: boolean,
    refusal: string?,
}

export type NetworkSnapshot = {
    mac: string?,
    state: string,
    online: boolean,
    parent_mac: string?,
    parent_name: string?,
    auto_discover: boolean,
    hardwired: boolean,
    can_manage: boolean,
    hubs: { HubRow },
}

-- Scoped to one entity and default setting during one synchronous refresh.
export type NetworkSnapshotCache = {
    network_link: LinkState?,
    network_auto_discover: boolean?,
}

type PendingOpKind = "join" | "release"

type PendingOp = {
    kind: PendingOpKind,
    auto: boolean,
    canceled: boolean,
    default_auto_discover: boolean,
    hub_mac: string?,
    hub_name: string?,
    actor: Handle?,
    entity: Handle,
    entity_key: string,
    tick: number,
}

type PendingEntry = {
    token: number,
    tick: number,
    kind: PendingOpKind,
    entity: Handle,
}

type ParentRecord = {
    entity: Handle,
    mac: string,
    name: string,
    online: boolean,
}

device_networking.AUTO_DISCOVER_FIELD = "lunatic/tfs:device_auto_discover"
device_networking.ACTIONS = table.freeze({
    network_auto_discover = 8,
    network_join = 32,
    network_disconnect = 0,
})

local MESSAGE_PREFIX = "lunatic/tfs:lib.device_networking."
local MSG_JOIN_REFUSED = MESSAGE_PREFIX .. "join_refused"
local MSG_ACCESS_DENIED = MESSAGE_PREFIX .. "access_denied"
local MSG_HUB_LOCKED = MESSAGE_PREFIX .. "hub_locked"
local MSG_HUB_OFFLINE = MESSAGE_PREFIX .. "hub_offline"
local MSG_OUT_OF_RANGE = MESSAGE_PREFIX .. "out_of_range"
local MSG_HARDWIRED = MESSAGE_PREFIX .. "hardwired"
local MSG_RELEASE_REFUSED = MESSAGE_PREFIX .. "release_refused"

local MAX_HUBS = 32
local MAX_MAC_BYTES = 32
local MAX_DETAIL_BYTES = 64
local PENDING_GUARD_TICKS = 4
local MAX_CUSTODY_DEPTH = 8

local registered = false
local next_token = 0
local pending_ops: { [number]: PendingOp } = {}
local pending_by_entity: { [string]: PendingEntry } = {}
local last_parent: { [string]: ParentRecord } = {}
local dropped_parent: { [string]: Handle } = {}
local refresh_handlers: { [string]: { (Handle) -> () } } = {}

local function notify(actor: Handle?, key: string): ()
    if actor ~= nil and actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    end
end

local function join_refusal_key(reason: string?): string
    if reason == "access_denied" then
        return MSG_ACCESS_DENIED
    elseif reason == "locked" then
        return MSG_HUB_LOCKED
    elseif reason == "offline" then
        return MSG_HUB_OFFLINE
    elseif reason == "out_of_range" then
        return MSG_OUT_OF_RANGE
    elseif reason == "hardwired" then
        return MSG_HARDWIRED
    end
    return MSG_JOIN_REFUSED
end

local function release_refusal_key(reason: string?): string?
    if reason == "unbound" then
        return nil
    elseif reason == "hardwired" then
        return MSG_HARDWIRED
    end
    return MSG_RELEASE_REFUSED
end

local function format_hub_detail(hub_name: string?, hub_mac: string?): string?
    local detail: string? = nil
    if
        hub_name ~= nil
        and hub_name ~= ""
        and hub_mac ~= nil
        and hub_mac ~= ""
        and hub_name ~= hub_mac
    then
        detail = hub_name .. " [" .. hub_mac .. "]"
    elseif hub_mac ~= nil and hub_mac ~= "" then
        detail = hub_mac
    elseif hub_name ~= nil and hub_name ~= "" then
        detail = hub_name
    end
    if detail ~= nil and #detail > MAX_DETAIL_BYTES then
        return string.sub(detail, 1, MAX_DETAIL_BYTES)
    end
    return detail
end

local function resolve_audit_actor(
    subject: Handle,
    actor: Handle?
): (connected_clients.ActorKind, string?)
    if subject.kind ~= "item" then
        return "root", nil
    end
    if actor == nil or not actor.alive then
        return "root", nil
    end
    if connected_clients.actor_is_silicon(actor) then
        return "silicon", connected_clients.resolve_actor_name(actor, subject)
    end
    return "user", connected_clients.resolve_actor_name(actor, subject)
end

local function active_pending(entity_key: string): PendingEntry?
    local entry = pending_by_entity[entity_key]
    if entry == nil then
        return nil
    end
    local op = pending_ops[entry.token]
    if op == nil then
        pending_by_entity[entity_key] = nil
        return nil
    end
    if sim.tick() - entry.tick > PENDING_GUARD_TICKS then
        pending_ops[entry.token] = nil
        pending_by_entity[entity_key] = nil
        return nil
    end
    return entry
end

local function is_pending(entity_key: string): boolean
    return active_pending(entity_key) ~= nil
end

local function begin_pending(entity: Handle, entity_key: string, op: PendingOp): number
    next_token += 1
    local token = next_token
    pending_ops[token] = op
    pending_by_entity[entity_key] = {
        token = token,
        tick = op.tick,
        kind = op.kind,
        entity = entity,
    }
    return token
end

local function clear_pending(entity_key: string, token: number): ()
    pending_ops[token] = nil
    local entry = pending_by_entity[entity_key]
    if entry ~= nil and entry.token == token then
        pending_by_entity[entity_key] = nil
    end
end

local function invoke_refresh_handlers(subject: Handle): ()
    local proto = subject.base or subject.prototype
    if proto == nil then
        return
    end
    local handlers = refresh_handlers[proto]
    if handlers == nil then
        return
    end
    for i = 1, #handlers do
        if not subject.alive then
            break
        end
        handlers[i](subject)
    end
end

local function on_join_done(ev: LinkJoinDonePayload): ()
    local token = ev.token
    if type(token) ~= "number" then
        return
    end
    local pending = pending_ops[token]
    if pending == nil or pending.kind ~= "join" then
        return
    end
    clear_pending(pending.entity_key, token)
    local subject = ev.subject
    if subject == nil or not subject.alive then
        return
    end
    if ev.result == "done" then
        local auto_disabled = pending.auto
            and not device_networking.auto_discover_enabled(subject, pending.default_auto_discover)
        if pending.canceled or auto_disabled then
            last_parent[pending.entity_key] = nil
            dropped_parent[pending.entity_key] = nil
            sim.link.release({ subject = subject })
            invoke_refresh_handlers(subject)
            return
        end
        dropped_parent[pending.entity_key] = nil
        if not pending.auto then
            device_networking.set_auto_discover(subject, false)
        end
        local link = sim.link_state(subject)
        local own_mac = if link ~= nil then link.mac else nil
        local hub_mac = if link ~= nil and link.parent ~= nil then link.parent else pending.hub_mac
        local hub_name = if link ~= nil and link.parent_name ~= nil and link.parent_name ~= ""
            then link.parent_name
            else pending.hub_name
        if link ~= nil and link.state == "online" and link.parent ~= nil then
            last_parent[pending.entity_key] = {
                entity = subject,
                mac = link.parent,
                name = if hub_name ~= nil and hub_name ~= "" then hub_name else link.parent,
                online = true,
            }
        end
        local actor_kind, actor_name = resolve_audit_actor(subject, pending.actor)
        connected_clients.record_change(subject, {
            actor_kind = actor_kind,
            actor_name = actor_name,
            source_mac = own_mac,
            source_name = subject.name,
            action = "network_join",
            detail = format_hub_detail(hub_name, hub_mac),
        })
    elseif pending.canceled then
        last_parent[pending.entity_key] = nil
        dropped_parent[pending.entity_key] = nil
        local link = sim.link_state(subject)
        if link ~= nil and link.parent ~= nil and not link.hardwired then
            sim.link.release({ subject = subject })
        end
    elseif not pending.auto then
        notify(pending.actor, join_refusal_key(ev.reason))
    end
    invoke_refresh_handlers(subject)
end

local function on_release_done(ev: LinkEndpointReleaseDonePayload): ()
    local token = ev.token
    if type(token) ~= "number" then
        return
    end
    local pending = pending_ops[token]
    if pending == nil or pending.kind ~= "release" then
        return
    end
    clear_pending(pending.entity_key, token)
    local subject = ev.subject
    if subject == nil or not subject.alive then
        return
    end
    if ev.result == "done" then
        last_parent[pending.entity_key] = nil
        dropped_parent[pending.entity_key] = nil
        local link = sim.link_state(subject)
        local own_mac = if link ~= nil then link.mac else nil
        local actor_kind, actor_name = resolve_audit_actor(subject, pending.actor)
        connected_clients.record_change(subject, {
            actor_kind = actor_kind,
            actor_name = actor_name,
            source_mac = own_mac,
            source_name = subject.name,
            action = "network_disconnect",
            detail = format_hub_detail(pending.hub_name, pending.hub_mac),
        })
    elseif not pending.auto then
        local refusal_key = release_refusal_key(ev.reason)
        if refusal_key ~= nil then
            notify(pending.actor, refusal_key)
        end
    end
    invoke_refresh_handlers(subject)
end

local function on_entity_despawn(ev: EntityDespawnDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    for key, rec in last_parent do
        if not rec.entity.alive then
            last_parent[key] = nil
        end
    end
    for key, entity in dropped_parent do
        if not entity.alive then
            dropped_parent[key] = nil
        end
    end
    for key, entry in pending_by_entity do
        if not entry.entity.alive then
            pending_ops[entry.token] = nil
            pending_by_entity[key] = nil
        end
    end
    for token, op in pending_ops do
        if not op.entity.alive then
            pending_ops[token] = nil
        end
    end
end

local function on_round_bootstrap(): ()
    table.clear(pending_ops)
    table.clear(pending_by_entity)
    table.clear(last_parent)
    table.clear(dropped_parent)
    next_token = 0
end

local function manual_join(entity: Handle, value: string?, actor: Handle?): ()
    local key = tostring(entity)
    local waiting = active_pending(key)
    if waiting ~= nil then
        local op = pending_ops[waiting.token]
        if op == nil or not op.auto or op.canceled then
            return
        end
        -- The user's choice replaces a join the device started by itself.
        clear_pending(key, waiting.token)
    end
    local resolved_actor = device_networking.effective_actor(entity, actor)
    local notify_target = if actor ~= nil and actor.alive then actor else resolved_actor
    if value == nil or value == "" or #value > MAX_MAC_BYTES then
        notify(notify_target, MSG_JOIN_REFUSED)
        return
    end
    local link = sim.link_state(entity)
    if link ~= nil and link.parent == value and link.state == "online" then
        return
    end
    local hub_name = value
    local hubs = sim.query.link_hubs(entity, resolved_actor)
    for i = 1, #hubs do
        local hub = hubs[i]
        if hub.mac == value then
            if hub.name ~= "" then
                hub_name = hub.name
            end
            break
        end
    end
    local token = begin_pending(entity, key, {
        kind = "join",
        auto = false,
        canceled = false,
        default_auto_discover = false,
        hub_mac = value,
        hub_name = hub_name,
        actor = notify_target,
        entity = entity,
        entity_key = key,
        tick = sim.tick(),
    })
    local refusal = sim.link.join({
        subject = entity,
        hub = value,
        actor = resolved_actor,
        token = token,
    })
    if refusal ~= nil then
        clear_pending(key, token)
        notify(notify_target, join_refusal_key(refusal))
    end
end

local function manual_disconnect(entity: Handle, actor: Handle?): ()
    device_networking.set_auto_discover(entity, false)
    local key = tostring(entity)
    local active = active_pending(key)
    if active ~= nil then
        if active.kind == "join" then
            local op = pending_ops[active.token]
            if op ~= nil then
                op.canceled = true
            end
        end
        return
    end
    local link = sim.link_state(entity)
    local prev_mac = if link ~= nil then link.parent else nil
    local prev_name = if link ~= nil and link.parent_name ~= nil and link.parent_name ~= ""
        then link.parent_name
        else prev_mac
    local resolved_actor = device_networking.effective_actor(entity, actor)
    local notify_target = if actor ~= nil and actor.alive then actor else resolved_actor
    local token = begin_pending(entity, key, {
        kind = "release",
        auto = false,
        canceled = false,
        default_auto_discover = false,
        hub_mac = prev_mac,
        hub_name = prev_name,
        actor = notify_target,
        entity = entity,
        entity_key = key,
        tick = sim.tick(),
    })
    local refusal = sim.link.release({
        subject = entity,
        actor = resolved_actor,
        token = token,
    })
    if refusal ~= nil then
        clear_pending(key, token)
        local refusal_key = release_refusal_key(refusal)
        if refusal_key ~= nil then
            notify(notify_target, refusal_key)
        end
    end
end

-- Every refusal message key this module sends, for `register()`.
function device_networking.message_keys(): { string }
    return {
        MSG_JOIN_REFUSED,
        MSG_ACCESS_DENIED,
        MSG_HUB_LOCKED,
        MSG_HUB_OFFLINE,
        MSG_OUT_OF_RANGE,
        MSG_HARDWIRED,
        MSG_RELEASE_REFUSED,
    }
end

-- Define shared entity fields, messages, and completion handlers once.
function device_networking.register(): ()
    if registered then
        return
    end
    registered = true
    connected_clients.register()
    sim.define("entity_field", device_networking.AUTO_DISCOVER_FIELD, {
        schema = "bool",
        replicate = "server",
    })
    for _, key in device_networking.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    sim.handle("link.join.done", { kind = "react" }, on_join_done)
    sim.handle("link.endpoint_release.done", { kind = "react" }, on_release_done)
    sim.handle("entity.despawn.done", { kind = "react" }, on_entity_despawn)
    sim.handle("round.bootstrap", { kind = "react" }, on_round_bootstrap)
end

-- Register a refresh callback invoked when join/release completes for `prototype`.
function device_networking.on_refresh(prototype: string, cb: (Handle) -> ()): ()
    local handlers = refresh_handlers[prototype]
    if handlers == nil then
        refresh_handlers[prototype] = { cb }
        return
    end
    for i = 1, #handlers do
        if handlers[i] == cb then
            return
        end
    end
    handlers[#handlers + 1] = cb
end

function device_networking.auto_discover_enabled(entity: Handle, default_on: boolean): boolean
    local stored = sim.field.get(entity, device_networking.AUTO_DISCOVER_FIELD)
    if type(stored) == "boolean" then
        return stored
    end
    return default_on
end

function device_networking.set_auto_discover(entity: Handle, enabled: boolean): ()
    sim.field.set({
        entity = entity,
        key = device_networking.AUTO_DISCOVER_FIELD,
        value = enabled,
    })
end

-- Resolve the live actor acting on `entity`, falling back to a carrying body.
function device_networking.effective_actor(entity: Handle, actor: Handle?): Handle?
    if actor ~= nil and actor.alive then
        return actor
    end
    if not entity.alive then
        return nil
    end
    local cur = sim.custody.holder(entity)
    for _ = 1, MAX_CUSTODY_DEPTH do
        if cur == nil or not cur.alive then
            return nil
        end
        if cur.kind == "body" then
            return cur
        end
        cur = sim.custody.holder(cur)
    end
    return nil
end

-- Build a plain-data network snapshot for `entity`'s UI panel.
function device_networking.snapshot(
    entity: Handle,
    actor: Handle?,
    default_auto_discover: boolean,
    cache: NetworkSnapshotCache?
): NetworkSnapshot
    local link: LinkState? = nil
    local auto_discover = default_auto_discover
    local cached = if cache ~= nil then cache.network_auto_discover else nil
    if cache ~= nil and cached ~= nil then
        link = cache.network_link
        auto_discover = cached
    else
        if entity.alive then
            link = sim.link_state(entity)
            auto_discover = device_networking.auto_discover_enabled(entity, default_auto_discover)
        end
        if cache ~= nil then
            cache.network_link = link
            cache.network_auto_discover = auto_discover
        end
    end
    local online = link ~= nil and link.state == "online"
    local parent_mac = if link ~= nil then link.parent else nil
    local parent_name = if link ~= nil and link.parent_name ~= nil and link.parent_name ~= ""
        then link.parent_name
        else nil
    if cached == nil and online and parent_mac ~= nil then
        last_parent[tostring(entity)] = {
            entity = entity,
            mac = parent_mac,
            name = parent_name or parent_mac,
            online = true,
        }
    end
    local hubs: { HubRow } = {}
    if link ~= nil then
        local resolved_actor = device_networking.effective_actor(entity, actor)
        local raw_hubs = sim.query.link_hubs(entity, resolved_actor)
        for i = 1, #raw_hubs do
            if i > MAX_HUBS then
                break
            end
            local hub = raw_hubs[i]
            hubs[#hubs + 1] = {
                mac = hub.mac,
                name = if hub.name ~= "" then hub.name else hub.mac,
                distance = hub.distance,
                online = hub.online,
                rooted = hub.rooted == true,
                locked = hub.locked,
                connected = hub.connected,
                available = hub.available,
                refusal = hub.refusal,
            }
        end
    end
    return {
        mac = if link ~= nil then link.mac else nil,
        state = if link ~= nil then link.state else "not_installed",
        online = online,
        parent_mac = parent_mac,
        parent_name = parent_name,
        auto_discover = auto_discover,
        hardwired = link ~= nil and link.hardwired == true,
        can_manage = link ~= nil and not link.hardwired,
        hubs = hubs,
    }
end

-- Build a deterministic string digest for detecting visible snapshot changes.
function device_networking.signature(snap: NetworkSnapshot): string
    local parts: { string } = {
        snap.mac or "",
        snap.state,
        if snap.online then "1" else "0",
        snap.parent_mac or "",
        snap.parent_name or "",
        if snap.auto_discover then "1" else "0",
        if snap.hardwired then "1" else "0",
    }
    for i = 1, #snap.hubs do
        local hub = snap.hubs[i]
        parts[#parts + 1] = hub.mac
            .. ":"
            .. hub.name
            .. ":"
            .. (if hub.online then "1" else "0")
            .. (if hub.rooted == true then "1" else "0")
            .. (if hub.available then "1" else "0")
            .. (if hub.connected then "1" else "0")
            .. (if hub.locked then "1" else "0")
            .. ":"
            .. tostring(hub.distance)
            .. ":"
            .. (hub.refusal or "")
    end
    return table.concat(parts, "|")
end

local function is_better_hub(a: LinkHub, b: LinkHub): boolean
    local a_rooted = a.rooted == true
    local b_rooted = b.rooted == true
    if a_rooted ~= b_rooted then
        return a_rooted
    end
    if a.distance ~= b.distance then
        return a.distance < b.distance
    end
    return a.mac < b.mac
end

local function pick_preferred_hub(hubs: { LinkHub }): LinkHub?
    local chosen: LinkHub? = nil
    for i = 1, #hubs do
        local hub = hubs[i]
        if hub.online and hub.available then
            if chosen == nil or is_better_hub(hub, chosen) then
                chosen = hub
            end
        end
    end
    return chosen
end

local function find_connected_hub(hubs: { LinkHub }, parent_mac: string?): LinkHub?
    for i = 1, #hubs do
        local hub = hubs[i]
        if hub.connected or (parent_mac ~= nil and hub.mac == parent_mac) then
            return hub
        end
    end
    return nil
end

-- Join the preferred online, available hub when auto-discover is enabled
-- (rooted hubs before unrooted, then nearest distance, then MAC). When already
-- online on an unrooted hub, re-home if an online, available rooted hub exists
-- without churning between hubs of equal rootedness.
function device_networking.auto_connect(
    entity: Handle,
    actor: Handle?,
    default_auto_discover: boolean
): boolean
    if not entity.alive then
        return false
    end
    if not device_networking.auto_discover_enabled(entity, default_auto_discover) then
        return false
    end
    local key = tostring(entity)
    if is_pending(key) then
        return false
    end
    local link = sim.link_state(entity)
    if link == nil or link.hardwired then
        return false
    end
    local resolved_actor = device_networking.effective_actor(entity, actor)
    local hubs = sim.query.link_hubs(entity, resolved_actor)
    local chosen = pick_preferred_hub(hubs)
    if chosen == nil then
        return false
    end
    if link.state == "online" then
        local current = find_connected_hub(hubs, link.parent)
        if current == nil or current.rooted == true then
            return false
        end
        if chosen.rooted ~= true or chosen.mac == link.parent then
            return false
        end
    end
    local token = begin_pending(entity, key, {
        kind = "join",
        auto = true,
        canceled = false,
        default_auto_discover = default_auto_discover,
        hub_mac = chosen.mac,
        hub_name = if chosen.name ~= "" then chosen.name else chosen.mac,
        actor = resolved_actor,
        entity = entity,
        entity_key = key,
        tick = sim.tick(),
    })
    local refusal = sim.link.join({
        subject = entity,
        hub = chosen.mac,
        actor = resolved_actor,
        token = token,
    })
    if refusal ~= nil then
        clear_pending(key, token)
        return false
    end
    return true
end

-- Handle `network_auto_discover`, `network_join`, and `network_disconnect`.
function device_networking.handle_action(
    entity: Handle,
    action: string,
    value: string?,
    actor: Handle?,
    default_auto_discover: boolean
): boolean
    if not entity.alive then
        return false
    end
    if action == "network_auto_discover" then
        local current = device_networking.auto_discover_enabled(entity, default_auto_discover)
        local next_val: boolean
        if value == "true" then
            next_val = true
        elseif value == "false" then
            next_val = false
        else
            next_val = not current
        end
        device_networking.set_auto_discover(entity, next_val)
        if next_val then
            device_networking.auto_connect(entity, actor, default_auto_discover)
        end
        return true
    elseif action == "network_join" then
        manual_join(entity, value, actor)
        return true
    elseif action == "network_disconnect" then
        manual_disconnect(entity, actor)
        return true
    end
    return false
end

-- Release any non-hardwired link when a device powers off without changing its
-- saved auto-discover preference or recording a manual user disconnect.
function device_networking.release_on_power_off(entity: Handle): ()
    local key = tostring(entity)
    last_parent[key] = nil
    dropped_parent[key] = nil
    local active = active_pending(key)
    if active ~= nil and active.kind == "join" then
        local op = pending_ops[active.token]
        if op ~= nil then
            op.canceled = true
        end
    end
    if not entity.alive then
        return
    end
    local link = sim.link_state(entity)
    if link ~= nil and link.parent ~= nil and not link.hardwired then
        sim.link.release({ subject = entity })
    end
end

-- Detect transitions between online and non-online states and record symmetric
-- `network_disconnect` / recovery `network_join` audit entries.
function device_networking.observe_link_drop(entity: Handle): boolean
    local key = tostring(entity)
    if not entity.alive then
        last_parent[key] = nil
        dropped_parent[key] = nil
        return false
    end
    local link = sim.link_state(entity)
    if link ~= nil and link.state == "online" and link.parent ~= nil then
        local parent_name = if link.parent_name ~= nil and link.parent_name ~= ""
            then link.parent_name
            else link.parent
        last_parent[key] = {
            entity = entity,
            mac = link.parent,
            name = parent_name,
            online = true,
        }
        if dropped_parent[key] ~= nil then
            dropped_parent[key] = nil
            connected_clients.record_change(entity, {
                actor_kind = "root",
                actor_name = nil,
                source_mac = link.mac,
                source_name = entity.name,
                action = "network_join",
                detail = format_hub_detail(parent_name, link.parent),
            })
            return true
        end
        return false
    end
    if is_pending(key) then
        return false
    end
    local prev = last_parent[key]
    if prev == nil then
        return false
    end
    last_parent[key] = nil
    dropped_parent[key] = entity
    connected_clients.record_change(entity, {
        actor_kind = "root",
        actor_name = nil,
        source_mac = if link ~= nil then link.mac else nil,
        source_name = entity.name,
        action = "network_disconnect",
        detail = format_hub_detail(prev.name, prev.mac),
    })
    return true
end

return device_networking
