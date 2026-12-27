-- The turbine on the device network: the core rotor advertises one
-- addressed service, `turbine.control`, for console, laptop and guest
-- requests. The seated AI may read status and send callback-authorized
-- orders. Connected clients, revocations and audit history live on the rotor.

local connected_clients = require("@lib/connected_clients")
local turbine = require("@lib/power/turbine")
local turbine_run = require("@lib/power/turbine_run")
local record_lib = require("@lib/power/turbine_record")
local station_ai_hosts = require("@lib/station_ai/hosts")

local turbine_service = {}

turbine_service.SERVICE = "turbine.control"
turbine_service.REPLY_KIND = "turbine.status"

export type Status = turbine_run.Readout
export type Reply = {
    kind: string,
    op: string,
    ok: boolean,
    reason: string?,
    revoked: boolean?,
    privileged: boolean?,
    silicon: boolean?,
    status: Status?,
    clients: { connected_clients.ClientRecord }?,
    history: { connected_clients.HistoryEntry }?,
}
export type Candidate = { mac: string, name: string }
export type CandidateLinkSample = { subject: Handle, link: LinkState? }
export type UplinkStatusContext = {
    source_prototype: string?,
    source_online_hub: boolean,
    source_suspended: boolean,
    recipient_online: boolean,
    recipient_suspended: boolean,
    reachable: boolean,
}
type UplinkOrderCheck = (Handle, LinkServiceDeliveryPayload) -> Handle?
type UplinkStatusCheck = (Handle, LinkServiceDeliveryPayload) -> boolean
type ControllerRequestCheck = (Handle, LinkServiceDeliveryPayload) -> boolean
export type LaptopSessionDecision = {
    is_silicon: boolean,
    reachable: boolean,
    revoked: boolean,
    should_touch: boolean,
    client_kind: connected_clients.ClientKind,
    auth_kind: connected_clients.ClientKind,
    audit_actor_kind: connected_clients.ActorKind,
}

local MAX_MAC_BYTES = 32
local MAX_TEXT_BYTES = 64

local OPS: { [string]: boolean } = {
    status = true,
    start = true,
    stop = true,
    set_intake = true,
    connect = true,
    disconnect_client = true,
}
table.freeze(OPS)

local ALLOWED_REQUEST_KEYS: { [string]: boolean } = {
    op = true,
    intake = true,
    client_mac = true,
    client_kind = true,
    client_name = true,
    actor_kind = true,
    actor_name = true,
}
table.freeze(ALLOWED_REQUEST_KEYS)

-- The run module's refusal words plus client-session refusals.
local REFUSALS: { [string]: boolean } = {
    not_linked = true,
    running = true,
    not_running = true,
    wrecked = true,
    too_fast = true,
    revoked = true,
    unauthorized = true,
}
table.freeze(REFUSALS)

local STATUS_NUMBERS: { string } = table.freeze({
    "rpm",
    "power_w",
    "integrity",
    "max_rpm",
    "max_temperature_k",
    "intake_k",
    "intake",
})

local rotors: { [string]: Handle } = {}
local uplink_order_check: UplinkOrderCheck? = nil
local uplink_status_check: UplinkStatusCheck? = nil
local controller_request_check: ControllerRequestCheck? = nil

local function finite(value: unknown): boolean
    return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function optional_short_string(value: unknown, max_bytes: number): boolean
    if value == nil then
        return true
    end
    return type(value) == "string" and #value >= 1 and #value <= max_bytes
end

local function clamp_intake(fraction: number): number
    if fraction < 0.01 then
        return 0.01
    end
    if fraction > 1 then
        return 1
    end
    return fraction
end

-- Whether `payload` is a request this service acts on. Both the rotor and
-- `lib/controller.luau` call this so malformed shapes never spend traffic.
function turbine_service.valid_request(payload: unknown): boolean
    if type(payload) ~= "table" then
        return false
    end
    local fields = payload :: { [unknown]: unknown }
    for key in fields do
        if type(key) ~= "string" or not ALLOWED_REQUEST_KEYS[key] then
            return false
        end
    end
    local op = fields.op
    if type(op) ~= "string" or not OPS[op] then
        return false
    end
    if fields.client_kind ~= nil and not connected_clients.is_valid_client_kind(fields.client_kind) then
        return false
    end
    if not optional_short_string(fields.client_name, MAX_TEXT_BYTES) then
        return false
    end
    if fields.actor_kind ~= nil and not connected_clients.is_valid_actor_kind(fields.actor_kind) then
        return false
    end
    if not optional_short_string(fields.actor_name, MAX_TEXT_BYTES) then
        return false
    end
    if op == "set_intake" then
        return finite(fields.intake) and fields.client_mac == nil
    end
    if op == "disconnect_client" then
        return type(fields.client_mac) == "string"
            and #(fields.client_mac :: string) >= 1
            and #(fields.client_mac :: string) <= MAX_MAC_BYTES
            and fields.intake == nil
    end
    return fields.intake == nil and fields.client_mac == nil
end

local function live_uplink(context: UplinkStatusContext): boolean
    return station_ai_hosts.is_network_box(context.source_prototype)
        and context.source_online_hub
        and not context.source_suspended
        and context.recipient_online
        and not context.recipient_suspended
        and context.reachable
end

-- A network box gets the AI status route only for its correlated telemetry poll.
function turbine_service.admit_uplink_status(
    payload: unknown,
    context: UplinkStatusContext,
    actual_telemetry_request: boolean
): boolean
    if not live_uplink(context) or not actual_telemetry_request or type(payload) ~= "table" then
        return false
    end
    local fields = payload :: { [unknown]: unknown }
    local has_op = false
    for key, value in fields do
        if key ~= "op" or value ~= "status" or has_op then
            return false
        end
        has_op = true
    end
    return has_op
end

-- AI orders accept only a bare start/stop or one finite, bounded intake value.
function turbine_service.valid_uplink_order(payload: unknown): boolean
    if type(payload) ~= "table" then
        return false
    end
    local fields = payload :: { [unknown]: unknown }
    local count = 0
    for key in fields do
        if type(key) ~= "string" or (key ~= "op" and key ~= "intake") then
            return false
        end
        count += 1
    end
    local op = fields.op
    if op == "start" or op == "stop" then
        return count == 1 and fields.intake == nil
    end
    local intake = fields.intake
    return op == "set_intake"
        and count == 2
        and finite(intake)
        and (intake :: number) >= 0.01
        and (intake :: number) <= 1
end

-- The source and destination must both be live on the addressed AI link.
function turbine_service.admit_uplink_order(payload: unknown, context: UplinkStatusContext): boolean
    return live_uplink(context) and turbine_service.valid_uplink_order(payload)
end

-- Install the sole callback that binds an AI role, request and current target.
function turbine_service.on_uplink_order(check: UplinkOrderCheck): ()
    uplink_order_check = check
end

-- Install the check that binds one status poll to the current AI telemetry watch.
function turbine_service.on_uplink_status(check: UplinkStatusCheck): ()
    uplink_status_check = check
end

-- Install the check that binds network-box traffic to its live guest request.
function turbine_service.on_controller_request(check: ControllerRequestCheck): ()
    controller_request_check = check
end

local function clean_status(value: unknown): Status?
    if type(value) ~= "table" then
        return nil
    end
    local fields = value :: { [string]: unknown }
    if type(fields.connected) ~= "boolean" or type(fields.active) ~= "boolean" then
        return nil
    end
    local status: Status = {
        connected = fields.connected :: boolean,
        active = fields.active :: boolean,
        rpm = 0,
        power_w = 0,
        integrity = 0,
        max_rpm = 0,
        max_temperature_k = 0,
        intake_k = 0,
        intake = 0,
    }
    local writable = status :: { [string]: unknown }
    for _, field in STATUS_NUMBERS do
        if not finite(fields[field]) then
            return nil
        end
        writable[field] = fields[field]
    end
    return status
end

local function clean_clients(value: unknown): { connected_clients.ClientRecord }?
    if value == nil then
        return nil
    end
    if type(value) ~= "table" then
        return nil
    end
    local out: { connected_clients.ClientRecord } = {}
    for _, row in value :: { unknown } do
        if #out >= connected_clients.MAX_CLIENTS then
            break
        end
        if type(row) == "table" then
            local rec = row :: { [string]: unknown }
            if
                type(rec.mac) == "string"
                and type(rec.name) == "string"
                and connected_clients.is_valid_client_kind(rec.kind)
                and finite(rec.connected_tick)
            then
                out[#out + 1] = {
                    mac = rec.mac,
                    name = rec.name,
                    kind = rec.kind :: connected_clients.ClientKind,
                    user_name = if type(rec.user_name) == "string" and rec.user_name ~= ""
                        then rec.user_name
                        else nil,
                    connected_tick = rec.connected_tick :: number,
                }
            end
        end
    end
    return out
end

local function clean_history(value: unknown): { connected_clients.HistoryEntry }?
    if value == nil then
        return nil
    end
    if type(value) ~= "table" then
        return nil
    end
    local out: { connected_clients.HistoryEntry } = {}
    for _, row in value :: { unknown } do
        if #out >= connected_clients.MAX_HISTORY then
            break
        end
        if type(row) == "table" then
            local rec = row :: { [string]: unknown }
            if
                finite(rec.tick)
                and connected_clients.is_valid_actor_kind(rec.actor_kind)
                and type(rec.action) == "string"
            then
                out[#out + 1] = {
                    tick = rec.tick :: number,
                    actor_kind = rec.actor_kind :: connected_clients.ActorKind,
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

-- A reply, re-spelled as fresh plain data, or nil where it is not one a
-- reader may trust. Consoles, remote laptop apps, and controller guests
-- accept only this sanitized copy.
function turbine_service.sanitize_reply(payload: unknown): Reply?
    if type(payload) ~= "table" then
        return nil
    end
    local fields = payload :: { [string]: unknown }
    local op = fields.op
    if
        fields.kind ~= turbine_service.REPLY_KIND
        or type(op) ~= "string"
        or not OPS[op]
        or type(fields.ok) ~= "boolean"
    then
        return nil
    end
    local reason = fields.reason
    if
        reason ~= nil
        and (
            type(reason) ~= "string"
            or (not REFUSALS[reason] and reason ~= "bad_request" and reason ~= "unreachable")
        )
    then
        return nil
    end
    local status: Status? = nil
    if fields.status ~= nil then
        status = clean_status(fields.status)
        if status == nil then
            return nil
        end
    end
    if fields.ok and status == nil then
        return nil
    end
    local privileged: boolean? = if type(fields.privileged) == "boolean"
        then fields.privileged
        else nil
    local revoked: boolean? = if type(fields.revoked) == "boolean" then fields.revoked else nil
    local silicon: boolean? = if type(fields.silicon) == "boolean" then fields.silicon else nil
    return {
        kind = turbine_service.REPLY_KIND,
        op = op :: string,
        ok = fields.ok :: boolean,
        reason = reason :: string?,
        revoked = revoked,
        privileged = privileged,
        silicon = silicon,
        status = status,
        clients = if privileged == true then clean_clients(fields.clients) else nil,
        history = if privileged == true then clean_history(fields.history) else nil,
    }
end

-- The refusal word inside the run module's message key, for replies.
local function reason_of(key: string?): string?
    if key == nil then
        return nil
    end
    local prefix = record_lib.MESSAGE
    if string.sub(key, 1, #prefix) == prefix then
        local word = string.sub(key, #prefix + 1)
        if REFUSALS[word] then
            return word
        end
    end
    return "bad_request"
end

local function actuate_order(
    rotor: Handle,
    op: string,
    intake: number?,
    actor: Handle?,
    actor_kind: connected_clients.ActorKind,
    actor_name: string?,
    source_mac: string,
    source_name: string
): (boolean, string?)
    local ok = false
    local refusal: string? = nil
    local detail: string? = nil
    if op == "start" then
        ok, refusal = turbine_run.start(rotor, actor)
    elseif op == "stop" then
        ok, refusal = turbine_run.stop(rotor, actor)
    elseif op == "set_intake" and intake ~= nil then
        local clamped = clamp_intake(intake)
        turbine_run.set_intake(rotor, clamped)
        detail = string.format("%.2f", clamped)
        ok = true
    else
        return false, "bad_request"
    end
    if ok then
        connected_clients.record_change(rotor, {
            actor_kind = actor_kind,
            actor_name = actor_name,
            source_mac = source_mac,
            source_name = source_name,
            action = op,
            detail = detail,
        })
    end
    return ok, reason_of(refusal)
end

local DEFAULT_CORE_NAME = "steam turbine core"

-- The hub a node answers to: its parent, or itself where it is one.
local function hub_of(state: LinkState): string?
    return if state.role == "endpoint" then state.parent else state.mac
end

-- Resolve a live sender handle and its link state from `rotor`'s link tree.
local function find_sender(rotor: Handle, mac: string): (Handle?, LinkState?)
    for _, node in sim.query.link_tree(rotor) do
        if node.alive then
            local state = sim.link_state(node)
            if state ~= nil and state.mac == mac then
                return node, state
            end
        end
    end
    return nil, nil
end

-- Every functional turbine standing on `subject`'s hub (or full tree when
-- `network_wide` is true for silicon viewers), ascending by address.
function turbine_service.candidates(
    subject: Handle,
    network_wide: boolean?,
    link_sample: CandidateLinkSample?
): { Candidate }
    local out: { Candidate } = {}
    local own = if link_sample ~= nil and link_sample.subject == subject
        then link_sample.link
        else sim.link_state(subject)
    if own == nil or own.suspended then
        return out
    end
    local hub = hub_of(own)
    if hub == nil and network_wide ~= true then
        return out
    end
    for _, node in sim.query.link_tree(subject) do
        if node.alive and turbine.is_core(node) then
            local state = sim.link_state(node)
            if
                state ~= nil
                and not state.suspended
                and (network_wide == true or state.parent == hub)
                and record_lib.linked(node)
            then
                out[#out + 1] = { mac = state.mac, name = node.name or DEFAULT_CORE_NAME }
            end
        end
    end
    return out
end

-- Find a live core rotor on `subject`'s hub matching `mac`, or nil.
function turbine_service.find_rotor_on_hub(subject: Handle, mac: string): Handle?
    local own = sim.link_state(subject)
    if own == nil or own.suspended then
        return nil
    end
    local hub = hub_of(own)
    if hub == nil then
        return nil
    end
    for _, node in sim.query.link_tree(subject) do
        if node.alive and turbine.is_core(node) then
            local state = sim.link_state(node)
            if state ~= nil and state.mac == mac and state.parent == hub then
                return node
            end
        end
    end
    return nil
end

local function advertise(rotor: Handle): ()
    if sim.link_state(rotor) == nil then
        return
    end
    sim.link.advertise({
        subject = rotor,
        service = turbine_service.SERVICE,
        name = rotor.name or DEFAULT_CORE_NAME,
    })
end

function turbine_service.reset(): ()
    table.clear(rotors)
end

-- Resolve access, revocation, and roster behavior for a request arriving from a
-- physical laptop. A silicon acting through a laptop never changes the laptop's
-- registered `kind` away from `"laptop"` and never clears its revocation.
function turbine_service.resolve_laptop_session(
    actor_kind: connected_clients.ActorKind?,
    on_same_hub: boolean,
    laptop_revoked: boolean
): LaptopSessionDecision
    local is_silicon = actor_kind == "silicon"
    return {
        is_silicon = is_silicon,
        reachable = if is_silicon then true else on_same_hub,
        revoked = not is_silicon and laptop_revoked,
        should_touch = not laptop_revoked,
        client_kind = "laptop" :: connected_clients.ClientKind,
        auth_kind = (if is_silicon then "silicon" else "laptop") :: connected_clients.ClientKind,
        audit_actor_kind = (
            if is_silicon then "silicon" else "user"
        ) :: connected_clients.ActorKind,
    }
end

function turbine_service.on_initialized(ev: EntityInitializeDonePayload): ()
    local rotor = ev.entity
    if not rotor.alive or not turbine.is_core(rotor) then
        return
    end
    rotors[tostring(rotor)] = rotor
    advertise(rotor)
end

function turbine_service.on_directory_changed(): ()
    for key, rotor in rotors do
        if not rotor.alive then
            rotors[key] = nil
        else
            advertise(rotor)
        end
    end
end

-- The reply a refused send stands in for, for bridges that must settle
-- a request no rotor ever saw (lib/controller.luau).
function turbine_service.failure_reply(payload: unknown): Reply
    local op = "status"
    if type(payload) == "table" then
        local asked = (payload :: { [string]: unknown }).op
        if type(asked) == "string" and OPS[asked] then
            op = asked
        end
    end
    return {
        kind = turbine_service.REPLY_KIND,
        op = op,
        ok = false,
        reason = "unreachable",
    }
end

-- `link.service.delivery` on the core rotor. Checks hub/tree reach,
-- revocation, and privilege; routes turbine operations through
-- `turbine_run`, logs state changes into the rotor's audit history,
-- and includes connected clients & history for privileged callers.
function turbine_service.on_delivery(ev: LinkServiceDeliveryPayload): ()
    local rotor = ev.self
    if ev.service ~= turbine_service.SERVICE or not rotor.alive then
        return
    end
    local payload: unknown = ev.payload
    local op = "status"
    if type(payload) == "table" and type((payload :: { [string]: unknown }).op) == "string" then
        local asked = (payload :: { [string]: unknown }).op :: string
        if OPS[asked] then
            op = asked
        end
    end
    local correlation = ev.reply
    local function reply(
        ok: boolean,
        reason: string?,
        with_status: boolean,
        privileged: boolean,
        revoked: boolean,
        for_silicon: boolean
    ): ()
        if correlation == nil then
            return
        end
        local body: { [string]: unknown } = {
            kind = turbine_service.REPLY_KIND,
            op = op,
            ok = ok,
            reason = reason,
            status = if with_status then turbine_run.readout(rotor) else nil,
        }
        if revoked then
            body.revoked = true
        end
        if for_silicon then
            body.silicon = true
        end
        if privileged and not revoked then
            body.privileged = true
            body.clients = connected_clients.list_clients(rotor)
            body.history = connected_clients.list_history(rotor)
        end
        sim.link.reply({
            subject = rotor,
            correlation = correlation,
            payload = body,
        })
    end
    local own = sim.link_state(rotor)
    if own == nil or own.suspended or ev.from == own.mac then
        reply(false, "unreachable", false, false, false, false)
        return
    end
    local sender, sender_state = find_sender(rotor, ev.from)
    if sender == nil or sender_state == nil or sender_state.suspended then
        reply(false, "unreachable", false, false, false, false)
        return
    end
    local on_same_hub = own.parent ~= nil
        and (ev.from == own.parent or sender_state.parent == own.parent)
    if not turbine_service.valid_request(payload) then
        if not on_same_hub then
            reply(false, "unreachable", false, false, false, false)
            return
        end
        reply(false, "bad_request", false, false, false, false)
        return
    end
    local request = payload :: {
        op: string,
        intake: number?,
        client_mac: string?,
        client_kind: connected_clients.ClientKind?,
        client_name: string?,
        actor_kind: connected_clients.ActorKind?,
        actor_name: string?,
    }
    -- Derive sender trust strictly from the live sender entity's prototype so
    -- untrusted DISL controllers cannot spoof embedded, laptop, or silicon roles.
    local sender_proto = sender.base or sender.prototype
    if station_ai_hosts.is_network_box(sender_proto) then
        local context = {
            source_prototype = sender_proto,
            source_online_hub = sender.alive
                and sender_state.role == "hub"
                and sender_state.state == "online",
            source_suspended = sender_state.suspended,
            recipient_online = rotor.alive and own.state == "online",
            recipient_suspended = own.suspended,
            reachable = true,
        }
        if request.op == "status" then
            local check = uplink_status_check
            local actual_telemetry_request = false
            if ev.result == "done" and correlation ~= nil and check ~= nil then
                actual_telemetry_request = check(sender, ev)
            end
            if turbine_service.admit_uplink_status(payload, context, actual_telemetry_request) then
                reply(true, nil, true, false, false, false)
                return
            end
        elseif request.op == "start" or request.op == "stop" or request.op == "set_intake" then
            local check = uplink_order_check
            local actor: Handle? = nil
            if ev.result == "done"
                and correlation ~= nil
                and check ~= nil
                and turbine_service.admit_uplink_order(payload, context)
            then
                actor = check(sender, ev)
            end
            if actor ~= nil then
                if not connected_clients.actor_is_silicon(actor) then
                    reply(false, "unauthorized", false, false, false, false)
                    return
                end
                local actor_name = connected_clients.resolve_actor_name(actor, nil) or actor.name
                local ok, refusal = actuate_order(
                    rotor,
                    request.op,
                    request.intake,
                    actor,
                    "silicon",
                    actor_name,
                    ev.from,
                    sender.name or ev.from
                )
                reply(ok, refusal, true, false, false, true)
                return
            end
        end
        local guest_check = controller_request_check
        if guest_check == nil or not guest_check(sender, ev) then
            reply(false, "unauthorized", false, false, false, false)
            return
        end
    end
    local registered_kind: connected_clients.ClientKind? = nil
    local auth_kind: connected_clients.ClientKind? = nil
    local is_silicon = false
    local should_touch = false
    local reachable = on_same_hub
    local source_name = sender.name or ev.from
    local audit_actor_kind: connected_clients.ActorKind = "user"
    local audit_actor_name: string? = sender.name or ev.from
    if sender_proto == turbine.CONSOLE then
        registered_kind = "embedded" :: connected_clients.ClientKind
        auth_kind = registered_kind
        should_touch = true
        reachable = on_same_hub
        source_name = sender.name or "turbine control computer"
        audit_actor_kind = "root" :: connected_clients.ActorKind
        audit_actor_name = nil
    elseif sender_proto == "laptop" then
        local laptop_revoked = connected_clients.is_revoked(rotor, ev.from)
        local decision =
            turbine_service.resolve_laptop_session(request.actor_kind, on_same_hub, laptop_revoked)
        if not decision.reachable then
            reply(false, "unreachable", false, false, false, decision.is_silicon)
            return
        end
        if decision.revoked then
            reply(false, "revoked", false, false, true, false)
            return
        end
        is_silicon = decision.is_silicon
        registered_kind = decision.client_kind
        auth_kind = decision.auth_kind
        should_touch = decision.should_touch
        reachable = decision.reachable
        source_name = sender.name or "laptop"
        audit_actor_kind = decision.audit_actor_kind
        audit_actor_name = request.actor_name
    end
    if not reachable then
        reply(false, "unreachable", false, false, false, is_silicon)
        return
    end
    if should_touch and registered_kind ~= nil then
        local ok_touch, touch_reason, client_added = connected_clients.touch_client(
            rotor,
            ev.from,
            source_name,
            registered_kind,
            if registered_kind == "embedded" then nil else audit_actor_name
        )
        if not ok_touch then
            reply(false, touch_reason or "revoked", false, false, touch_reason == "revoked", is_silicon)
            return
        end
        if client_added then
            connected_clients.record_change(rotor, {
                actor_kind = audit_actor_kind,
                actor_name = audit_actor_name,
                source_mac = ev.from,
                source_name = source_name,
                action = "connect_client",
                detail = source_name .. " [" .. ev.from .. "]",
            })
        end
    end
    local privileged =
        connected_clients.has_privileged_access(rotor, auth_kind, ev.from, on_same_hub)

    if request.op == "connect" then
        reply(true, nil, true, privileged, false, is_silicon)
    elseif request.op == "disconnect_client" then
        if not privileged then
            reply(false, "unauthorized", true, false, false, is_silicon)
            return
        end
        local target_mac = request.client_mac :: string
        local target_is_laptop = false
        for _, client in connected_clients.list_clients(rotor) do
            if client.mac == target_mac then
                target_is_laptop = client.kind == "laptop"
                break
            end
        end
        if not target_is_laptop then
            reply(false, "unauthorized", true, privileged, false, is_silicon)
            return
        end
        connected_clients.disconnect_client(rotor, target_mac, {
            actor_kind = audit_actor_kind,
            actor_name = audit_actor_name,
            source_mac = ev.from,
            source_name = source_name,
            action = "disconnect_client",
            detail = target_mac,
        })
        local self_revoked = registered_kind == "laptop" and not is_silicon and target_mac == ev.from
        reply(true, nil, not self_revoked, privileged and not self_revoked, self_revoked, is_silicon)
    elseif request.op == "start" or request.op == "stop" or request.op == "set_intake" then
        local changed, refusal = actuate_order(
            rotor,
            request.op,
            request.intake,
            nil,
            audit_actor_kind,
            audit_actor_name,
            ev.from,
            source_name
        )
        reply(changed, refusal, true, privileged, false, is_silicon)
    else
        reply(true, nil, true, privileged, false, is_silicon)
    end
end

return turbine_service
