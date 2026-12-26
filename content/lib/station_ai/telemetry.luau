-- One live turbine selection and one correlated request at a time.
local turbine = require("@lib/power/turbine")
local turbine_run = require("@lib/power/turbine_run")
local turbine_service = require("@lib/power/turbine_service")
local station_ai_hosts = require("@lib/station_ai/hosts")

local telemetry = {}

local STATUS_FRESH_SECONDS = 3
local REQUEST_INTERVAL_SECONDS = 2
local REQUEST_TIMEOUT_SECONDS = 4
local REFUSAL_SECONDS = 5
local MAX_EARLY_REPLIES = 8
local REQUEST_TOKEN_PREFIX = "station_ai.turbine.telemetry/"

type EarlyReply = {
    correlation: LinkReplyToken,
    reply: turbine_service.Reply?,
}

type Order = {
    authorize: () -> Handle?,
    intake: number?,
    previous: number,
}

type Request = {
    op: string,
    order: Order?,
    id: string,
    started_at: number,
    correlation: LinkReplyToken?,
    early_replies: { EarlyReply },
}

type Watch = {
    uplink: Handle,
    uplink_mac: string,
    rotor: Handle,
    rotor_mac: string,
    last_request_at: number?,
    refused_until: number?,
    request: Request?,
    status: turbine_service.Status?,
    status_at: number?,
}

local watch: Watch? = nil
local next_request_id = 0

local function online(link: LinkState?): boolean
    return link ~= nil and link.state == "online" and not link.suspended and link.mac ~= ""
end

local function same_pair(current: Watch, uplink: Handle, uplink_mac: string, rotor: Handle, rotor_mac: string): boolean
    return current.uplink == uplink
        and current.uplink_mac == uplink_mac
        and current.rotor == rotor
        and current.rotor_mac == rotor_mac
end

local function copy_status(status: turbine_service.Status): turbine_service.Status
    return {
        connected = status.connected,
        active = status.active,
        rpm = status.rpm,
        power_w = status.power_w,
        integrity = status.integrity,
        max_rpm = status.max_rpm,
        max_temperature_k = status.max_temperature_k,
        intake_k = status.intake_k,
        intake = status.intake,
    }
end

local function fail_request(current: Watch): ()
    if current.request ~= nil and current.request.op ~= "status" then
        current.refused_until = sim.tick() + sim.ticks(REFUSAL_SECONDS)
    end
    current.request = nil
    current.status = nil
    current.status_at = nil
end

local function finish_reply(current: Watch, reply: turbine_service.Reply?): ()
    local request = current.request
    if
        request == nil
        or reply == nil
        or not reply.ok
        or reply.op ~= request.op
        or request.order ~= nil
        or reply.status == nil
        or reply.revoked == true
        or reply.reason == "revoked"
    then
        fail_request(current)
        return
    end
    current.request = nil
    current.status = reply.status
    current.status_at = sim.tick()
end

local function remember_early_reply(request: Request, correlation: LinkReplyToken, reply: turbine_service.Reply?): ()
    if #request.early_replies >= MAX_EARLY_REPLIES then
        table.remove(request.early_replies, 1)
    end
    request.early_replies[#request.early_replies + 1] = { correlation = correlation, reply = reply }
end

local function accept_early_reply(current: Watch, request: Request): boolean
    local correlation = request.correlation
    if correlation == nil then
        return false
    end
    for _, early in request.early_replies do
        if early.correlation == correlation then
            finish_reply(current, early.reply)
            return true
        end
    end
    request.early_replies = {}
    return false
end

local function select_pair(uplink: Handle, uplink_mac: string, rotor: Handle, rotor_mac: string): Watch
    local previous = watch
    if previous ~= nil and same_pair(previous, uplink, uplink_mac, rotor, rotor_mac) then
        return previous
    end
    local selected: Watch = {
        uplink = uplink,
        uplink_mac = uplink_mac,
        rotor = rotor,
        rotor_mac = rotor_mac,
        last_request_at = nil,
        refused_until = nil,
        request = nil,
        status = nil,
        status_at = nil,
    }
    watch = selected
    return selected
end

local function issue(current: Watch, op: string, order: Order?): ()
    next_request_id += 1
    local request_id = REQUEST_TOKEN_PREFIX .. tostring(next_request_id)
    local now = sim.tick()
    current.last_request_at = now
    current.request = {
        id = request_id,
        op = op,
        order = order,
        started_at = now,
        correlation = nil,
        early_replies = {},
    }
    -- A status poll can overlap a still-fresh sample. An order invalidates
    -- that sample until the addressed reply confirms what actually happened.
    if op ~= "status" then
        current.status = nil
        current.status_at = nil
    end
    sim.link.send({
        subject = current.uplink,
        to = current.rotor_mac,
        service = turbine_service.SERVICE,
        payload = { op = op, intake = if order then order.intake else nil },
        request = true,
        token = request_id,
    })
end

-- Renew from the open panel before expiry. Command validation only reads
-- an existing fresh sample and never starts a competing background poll.
-- Only the passive focus may supply links from the current directory.
-- Control decisions always resolve both endpoints here.
function telemetry.read(
    uplink: Handle,
    rotor: Handle,
    renew: boolean?,
    directory_uplink: LinkState?,
    directory_rotor: LinkState?
): turbine_service.Status?
    if
        not uplink.alive
        or not station_ai_hosts.is_network_box(uplink.base or uplink.prototype)
        or not rotor.alive
        or not turbine.is_core(rotor)
    then
        watch = nil
        return nil
    end
    local uplink_link = directory_uplink or sim.link_state(uplink)
    local rotor_link = directory_rotor or sim.link_state(rotor)
    if not online(uplink_link) or not online(rotor_link) then
        watch = nil
        return nil
    end
    local active_uplink_link = uplink_link :: LinkState
    local active_rotor_link = rotor_link :: LinkState
    local current = select_pair(uplink, active_uplink_link.mac, rotor, active_rotor_link.mac)
    local now = sim.tick()
    local status = current.status
    local status_at = current.status_at
    local fresh = if status ~= nil and status_at ~= nil and now - status_at <= sim.ticks(STATUS_FRESH_SECONDS)
        then copy_status(status) else nil
    if not renew then
        return fresh
    end
    local request = current.request
    if request ~= nil then
        if now - request.started_at < sim.ticks(REQUEST_TIMEOUT_SECONDS) then
            return fresh
        end
        fail_request(current)
        fresh = nil
    end
    local last_request_at = current.last_request_at
    if last_request_at ~= nil and now - last_request_at < sim.ticks(REQUEST_INTERVAL_SECONDS) then
        return fresh
    end
    issue(current, "status", nil)
    return fresh
end

function telemetry.refused(uplink: Handle, rotor: Handle): boolean
    local current = watch
    return current ~= nil and current.uplink == uplink and current.rotor == rotor
        and current.refused_until ~= nil and sim.tick() < current.refused_until
end

-- The console supplies a fresh custody check to run once, on the rotor's delivery.
function telemetry.operate(
    uplink: Handle,
    rotor: Handle,
    op: string,
    intake: number?,
    authorize: () -> Handle?
): boolean
    local status = telemetry.read(uplink, rotor)
    local current = watch
    if status == nil or not status.connected or current == nil then
        return false
    end
    -- An order can supersede only a read. Send IDs and reply tokens keep
    -- late samples from acknowledging an order or restoring stale controls.
    if current.request ~= nil and current.request.op ~= "status" then
        return false
    end
    if op ~= "start" and op ~= "stop" and op ~= "set_intake" then
        return false
    end
    current.refused_until = nil
    issue(current, op, { authorize = authorize, intake = intake, previous = status.intake })
    return true
end

-- Admit only the poll issued by this watch, matched by its opaque reply token.
function telemetry.is_status_request(sender: Handle, ev: LinkServiceDeliveryPayload): boolean
    local current = watch
    if
        current == nil
        or current.uplink ~= sender
        or current.rotor ~= ev.self
        or ev.service ~= turbine_service.SERVICE
        or ev.from ~= current.uplink_mac
        or ev.result ~= "done"
    then
        return false
    end
    local request = current.request
    return request ~= nil
        and request.op == "status"
        and request.order == nil
        and request.correlation ~= nil
        and request.correlation == ev.reply
end

-- A matching delivery spends this order even if custody or the valve changed.
function telemetry.take_order(sender: Handle, ev: LinkServiceDeliveryPayload): Handle?
    local current = watch
    if current == nil or current.uplink ~= sender or current.rotor ~= ev.self
        or ev.service ~= turbine_service.SERVICE or ev.from ~= current.uplink_mac then
        return nil
    end
    local request = current.request
    -- A queued console command can reach its service on the following tick.
    if request == nil or sim.tick() > request.started_at + 1 or request.correlation == nil
        or request.correlation ~= ev.reply or ev.payload.op ~= request.op then
        return nil
    end
    local order = request.order
    if order == nil or ev.payload.intake ~= order.intake then
        return nil
    end
    request.order = nil
    local link = sim.link_state(ev.self)
    if link == nil or link.mac ~= current.rotor_mac then
        return nil
    end
    local status = turbine_run.readout(ev.self)
    if not status.connected or (order.intake ~= nil and status.intake ~= order.previous) then
        return nil
    end
    return order.authorize()
end

-- Match the native send completion before accepting any response correlation.
function telemetry.on_send_done(ev: LinkServiceSendDonePayload): ()
    local current = watch
    if
        current == nil
        or ev.self ~= current.uplink
        or ev.to ~= current.rotor_mac
        or ev.service ~= turbine_service.SERVICE
    then
        return
    end
    local request = current.request
    if request == nil or ev.token ~= request.id then
        return
    end
    if ev.result ~= "done" or not ev.requested or ev.correlation == nil then
        fail_request(current)
        return
    end
    request.correlation = ev.correlation
    accept_early_reply(current, request)
end

-- Accept only the selected rotor's sanitized status with the native token.
function telemetry.on_reply(ev: LinkServiceReplyPayload): ()
    local current = watch
    if
        current == nil
        or ev.self ~= current.uplink
        or ev.from ~= current.rotor_mac
        or ev.service ~= turbine_service.SERVICE
        or ev.result ~= "done"
    then
        return
    end
    local request = current.request
    if request == nil then
        return
    end
    local reply = turbine_service.sanitize_reply(ev.payload)
    local correlation = request.correlation
    if correlation ~= nil then
        if ev.correlation == correlation then
            finish_reply(current, reply)
        end
        return
    end
    remember_early_reply(request, ev.correlation, reply)
end

function telemetry.reset(): ()
    watch = nil
    next_request_id += 1
end

turbine_service.on_uplink_status(telemetry.is_status_request)

return telemetry
