-- One live turbine selection and correlated addressed AI device orders.
local research_tuning = require("@lib/research/tuning")
local server_rack = require("@lib/research/server_rack")
local server_state = require("@lib/research/server_state")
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
local MAX_RACK_ORDERS = 16
local REQUEST_TOKEN_PREFIX = "station_ai.turbine.telemetry/"
local RACK_TOKEN_PREFIX = "station_ai.research.rack/"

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

type RackOrder = {
    id: string,
    uplink: Handle,
    uplink_mac: string,
    rack: Handle,
    rack_mac: string,
    bay: number,
    pct: number,
    actor: Handle,
    authorize: () -> Handle?,
    started_at: number,
    correlation: LinkReplyToken?,
}

local watch: Watch? = nil
local next_request_id = 0
local rack_orders: { RackOrder } = {}
local rack_refused_until: number? = nil

local function prune_rack_orders(now: number): ()
    local max_age = sim.ticks(REQUEST_TIMEOUT_SECONDS)
    local write_idx = 1
    for read_idx = 1, #rack_orders do
        local entry = rack_orders[read_idx]
        if
            entry.uplink.alive
            and entry.rack.alive
            and entry.actor.alive
            and now - entry.started_at <= max_age
        then
            if write_idx ~= read_idx then
                rack_orders[write_idx] = entry
            end
            write_idx += 1
        end
    end
    for idx = write_idx, #rack_orders do
        rack_orders[idx] = nil
    end
end

local function drop_rack_order(index: number): ()
    for shift = index, #rack_orders - 1 do
        rack_orders[shift] = rack_orders[shift + 1]
    end
    rack_orders[#rack_orders] = nil
end

local function notify_rack_refused(actor: Handle?): ()
    rack_refused_until = sim.tick() + sim.ticks(REFUSAL_SECONDS)
    if actor ~= nil and actor.alive then
        sim.message.send({
            recipient = actor,
            message = sim.msg(research_tuning.AI_TAMPER_REFUSED_KEY, {}),
        })
    end
end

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

-- Send one single-use addressed `research.rack` share change from an online AI hub.
function telemetry.operate_rack(
    uplink: Handle,
    rack: Handle,
    bay: number,
    pct: number,
    actor: Handle,
    authorize: () -> Handle?
): boolean
    if
        not uplink.alive
        or not rack.alive
        or not actor.alive
        or (rack.base or rack.prototype) ~= research_tuning.RACK_PROTOTYPE
    then
        return false
    end
    local uplink_link = station_ai_hosts.is_online_hub(uplink)
    local rack_link = sim.link_state(rack)
    if
        uplink_link == nil
        or not online(rack_link)
        or rack_link == nil
        or rack_link.parent == nil
    then
        return false
    end
    if
        bay % 1 ~= 0
        or bay < 1
        or bay > server_rack.BAY_COUNT
        or pct ~= pct
        or pct < server_state.MIN_AI_SHARE_PCT
        or pct > server_state.MAX_AI_SHARE_PCT
    then
        return false
    end
    local reachable = false
    for _, node in sim.query.link_tree(uplink) do
        if node == rack then
            reachable = true
            break
        end
    end
    if not reachable then
        return false
    end
    local now = sim.tick()
    prune_rack_orders(now)
    if #rack_orders >= MAX_RACK_ORDERS then
        drop_rack_order(1)
    end
    next_request_id += 1
    local request_id = RACK_TOKEN_PREFIX .. tostring(next_request_id)
    local clamped = server_state.clamp_ai_share(pct)
    rack_orders[#rack_orders + 1] = {
        id = request_id,
        uplink = uplink,
        uplink_mac = uplink_link.mac,
        rack = rack,
        rack_mac = rack_link.mac,
        bay = bay,
        pct = clamped,
        actor = actor,
        authorize = authorize,
        started_at = now,
        correlation = nil,
    }
    sim.link.send({
        subject = uplink,
        to = rack_link.mac,
        service = research_tuning.RACK_SERVICE,
        payload = { op = "set_ai_share", bay = bay, pct = clamped },
        request = true,
        token = request_id,
    })
    return true
end

-- Verify and consume one pending `research.rack` order on rack delivery.
function telemetry.take_rack_order(sender: Handle, ev: LinkServiceDeliveryPayload): Handle?
    if
        ev.service ~= research_tuning.RACK_SERVICE
        or ev.result ~= "done"
        or ev.reply == nil
        or type(ev.payload) ~= "table"
    then
        return nil
    end
    local fields = ev.payload :: { [string]: unknown }
    if fields.op ~= "set_ai_share" then
        return nil
    end
    local now = sim.tick()
    prune_rack_orders(now)
    for idx = 1, #rack_orders do
        local order = rack_orders[idx]
        if
            order.uplink == sender
            and order.rack == ev.self
            and order.uplink_mac == ev.from
            and fields.bay == order.bay
            and fields.pct == order.pct
            and (order.correlation == nil or order.correlation == ev.reply)
        then
            drop_rack_order(idx)
            return order.authorize()
        end
    end
    return nil
end

function telemetry.rack_refused(): boolean
    return rack_refused_until ~= nil and sim.tick() < rack_refused_until
end

-- Match the native send completion before accepting any response correlation.
function telemetry.on_send_done(ev: LinkServiceSendDonePayload): ()
    if ev.service == research_tuning.RACK_SERVICE then
        local now = sim.tick()
        prune_rack_orders(now)
        for idx = 1, #rack_orders do
            local order = rack_orders[idx]
            if order.uplink == ev.self and ev.token == order.id then
                if ev.result ~= "done" or not ev.requested or ev.correlation == nil then
                    local actor = order.actor
                    drop_rack_order(idx)
                    notify_rack_refused(actor)
                else
                    order.correlation = ev.correlation
                end
                return
            end
        end
        return
    end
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

-- Accept only the selected rotor's sanitized status or a `research.rack` reply.
function telemetry.on_reply(ev: LinkServiceReplyPayload): ()
    if ev.service == research_tuning.RACK_SERVICE then
        if not station_ai_hosts.is_network_box(ev.self.base or ev.self.prototype) then
            return
        end
        local reply = server_rack.sanitize_reply(ev.payload)
        if ev.result ~= "done" or reply == nil or not reply.ok then
            local ai_body = station_ai_hosts.hosted_ai(ev.self)
            notify_rack_refused(ai_body)
        end
        return
    end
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

-- Reset both turbine telemetry and round-local rack orders on `round.bootstrap`.
function telemetry.reset_all(): ()
    watch = nil
    table.clear(rack_orders)
    rack_refused_until = nil
    next_request_id += 1
end

turbine_service.on_uplink_status(telemetry.is_status_request)
server_rack.on_uplink_order(telemetry.take_rack_order)

return telemetry
