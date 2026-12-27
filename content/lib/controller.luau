-- Capability-scoped controller program slot: only joined, reachable members enter the guest.
local belt = require("@lib/process/belt")
local device_queue = require("@lib/device_queue")
local controller_service = require("@lib/controller_service")
local guest_plan = require("@lib/guest_plan")
local turbine_service = require("@lib/power/turbine_service")
local program_slot = require("@lib/program_slot")

export type Voice = { at: TileAddress, said: { [string]: boolean } }
export type Event = {
    kind: string,
    id: string?,
    mac: string?,
    sequence: number?,
    engineering: boolean?,
    success: boolean?,
    reason: "unsupported"?,
    operation: string?,
    service: string?,
    payload: unknown,
    request_id: string?,
    origin: string?,
}
type DoorCommand = { op: "open" | "close" | "toggle", mac: string, id: string }
type BoltCommand = { op: "bolt", mac: string, id: string, bolted: boolean }
type EmergencyCommand = { op: "emergency", mac: string, id: string, emergency: boolean }
type VentCommand = { op: "vent", mac: string, id: string } & (
    { on: false, target: unknown, direction: unknown }
    | { on: true, target: number, direction: "fill" | "drain" }
)
type BeltCommand = { op: "belt", mac: string, id: string, running: boolean, reversed: boolean? }
type WatchCommand = {
    op: "watch",
    mac: string,
    id: string,
    target: number,
    comparison: "at_least" | "below",
    seconds: number,
}
type ServiceCommand = controller_service.Command
type DeviceCommand = DoorCommand | BoltCommand | EmergencyCommand | VentCommand | WatchCommand | BeltCommand
type Command = DeviceCommand | ServiceCommand
type PendingService = { host: Handle, active: ServiceCommand? }
type Timer = { id: string, seconds: number }
type Plan = {
    commands: { Command },
    status: string?,
    timer: (Timer | false)?,
    replace: boolean?,
    accepted: boolean?,
}
type MessageEvent = {
    read self: Handle,
    read from: string,
    read payload: unknown,
    read service: string?,
    read correlation: LinkReplyToken?,
}
type DoorSnapshot = {
    open: boolean,
    powered: boolean,
    moving: boolean,
    bolted: boolean,
    emergency: boolean,
}
type MemberRow = {
    mac: string,
    kind: string,
    class: string?,
    x: number,
    y: number,
    door: DoorSnapshot?,
    vent: AtmosRead?,
    air: SenseRead?,
    belt: belt.BeltSettings?,
}
local controller = {}
-- Opaque task resources only; deadlines and guest state remain entity-owned.
local timers: { [string]: { host: Handle, task: Task } } = {}
local pending_services: { [string]: PendingService } = {}

-- Floor drains and scuppers. They have no dial a program could work, and one
-- offered as a vent would be a second fan in an airlock's count.
local DRAIN_CLASS = "drain"

local DIRECTORY_SERVICES = { "fax.print", "fax.send", turbine_service.SERVICE }

local function members(host: Handle)
    for key, pending in pending_services do
        if pending.host == nil or not pending.host.alive then
            pending_services[key] = nil
        end
    end
    local hs = sim.link_state(host)
    local handles: { [string]: Handle } = {}
    local rows: { MemberRow } = {}
    local directory: { ServiceDescriptor } = {}
    if hs == nil or hs.suspended then
        return handles, rows, directory
    end
    local reach: { [string]: boolean } = {}
    for _, obj in sim.query.link_reach(host) do
        local state = sim.link_state(obj)
        if state then
            reach[state.mac] = true
        end
    end
    -- A program works what somebody joined to its host. What the network
    -- joined by itself, for standing near, is not its business.
    for _, obj in sim.query.link_members(host) do
        local state = sim.link_state(obj)
        if
            state
            and state.class ~= DRAIN_CLASS
            and not state.hardwired
            and not state.suspended
            and reach[state.mac]
        then
            local leaf = sim.door.state(obj)
            -- Programs keep device rows as plain data: the leaf's state
            -- without its handle, which only this controller orders by.
            local door: DoorSnapshot? = leaf
                and {
                    open = leaf.open,
                    powered = leaf.powered,
                    moving = leaf.moving,
                    bolted = leaf.latches.bolted == true,
                    emergency = leaf.latches.emergency == true,
                }
            local vent = sim.atmos.read(obj)
            local air = sim.sense.read(obj)
            local kind = door and "door"
                or (
                    vent and "vent"
                    or (
                        state.class == "control_button" and "button"
                        or (state.class == "sensor" and "sensor" or (state.class == belt.CLASS and "belt" or nil))
                    )
                )
            if kind then
                handles[state.mac] = obj
                local tile = assert(obj.tile)
                rows[#rows + 1] = {
                    mac = state.mac,
                    kind = kind,
                    class = state.class,
                    x = tile.x,
                    y = tile.y,
                    door = door,
                    vent = vent,
                    air = air,
                    belt = if kind == "belt" then belt.settings(obj) else nil,
                }
            end
        end
    end
    -- Keep the service directory separate from direct members. A reachable
    -- service may be behind another endpoint and still be a legal target.
    for _, service in DIRECTORY_SERVICES do
        local cursor: number? = 0
        local pages = 0
        repeat
            local page = sim.query.link_directory(host, service, cursor)
            if page.rows ~= nil then
                for _, row in page.rows do
                    directory[#directory + 1] = { mac = row.mac, service = row.service, name = row.name }
                end
            end
            cursor = page.next
            pages += 1
        until cursor == nil or pages >= 32
    end
    return handles, rows, directory
end

-- Guest deadlines arrive in seconds: above zero through 60, the same
-- maximum `sim.sleep` documents. Nonfinite and negative fail here.
local function duration(s: unknown): boolean
    return type(s) == "number" and s == s and s > 0 and s <= 60
end
-- Controller timers use `sim.ticks` ceiling rounding at the round's rate.
local function deadline_ticks(seconds: number): number
    return sim.ticks(seconds)
end
local function address(s: unknown): boolean
    return type(s) == "string"
        and #s == 17
        and s == s:lower()
        and s:match("^%x%x%-%x%x%-%x%x%-%x%x%-%x%x%-%x%x$") ~= nil
end

local BUTTON_SEQUENCE_FIELD = "lunatic/tfs:button_sequence"
local CONTROLLER_REQUEST_FIELD = "lunatic/tfs:controller_request"
local CONTROLLER_STATUS_FIELD = "lunatic/tfs:controller_status"
local CONTROLLER_TIMER_FIELD = "lunatic/tfs:controller_timer"

type SeenRequest = { mac: string, seq: number }

-- The statuses a room hears. A button event's `voice` repeats one to every
-- press, said at the pressed button's tile, once per packet (`said`).
local STATUS_LINES: { [string]: string } = {
    fault = "lunatic/tfs:lib.controller.fault",
    denied = "lunatic/tfs:lib.controller.denied",
    unprogrammed = "lunatic/tfs:lib.controller.unprogrammed",
    failsafe = "lunatic/tfs:lib.controller.failsafe",
}
local function status(host: Handle, value: string, voice: Voice?): ()
    local line = STATUS_LINES[value]
    if sim.field.get(host, CONTROLLER_STATUS_FIELD) == value and not (voice and line) then
        return
    end
    sim.field.set({ entity = host, key = CONTROLLER_STATUS_FIELD, value = value })
    if line == nil or (voice and voice.said[value]) then
        return
    end
    local at = if voice then voice.at else host.tile
    if at == nil then
        return
    end
    if voice then
        voice.said[value] = true
    end
    sim.message.broadcast({
        at = at,
        radius = 5,
        message = sim.msg(line, {}),
    })
end

local function fail(host: Handle, handles: { [string]: Handle }, why: string, voice: Voice?): ()
    device_queue.clear(host)
    local commands = {}
    for mac, obj in handles do
        if sim.atmos.read(obj) then
            commands[#commands + 1] = { mac = mac, op = "vent", id = "fault", on = false }
        end
    end
    if #commands > 0 then
        device_queue.send(host, { kind = "device.commands", commands = commands })
    end
    status(host, why, voice)
    sim.field.clear({ entity = host, key = CONTROLLER_TIMER_FIELD })
    local key = tostring(host)
    if timers[key] then
        timers[key].task:cancel()
        timers[key] = nil
    end
end

local PLAN_FIELDS: { [string]: boolean } = {
    commands = true,
    status = true,
    timer = true,
    replace = true,
    accepted = true,
}
table.freeze(PLAN_FIELDS)
local TIMER_FIELDS: { [string]: boolean } = { id = true, seconds = true }
table.freeze(TIMER_FIELDS)
local COMMAND_FIELDS: { [string]: { [string]: boolean } } = {
    open = { mac = true, op = true, id = true },
    close = { mac = true, op = true, id = true },
    toggle = { mac = true, op = true, id = true },
    bolt = { mac = true, op = true, id = true, bolted = true },
    emergency = { mac = true, op = true, id = true, emergency = true },
    vent = { mac = true, op = true, id = true, on = true, direction = true, target = true },
    watch = { mac = true, op = true, id = true, target = true, comparison = true, seconds = true },
    belt = { mac = true, op = true, id = true, running = true, reversed = true },
    -- The controller host originates an addressed service request. `to` is
    -- data and native link.send checks the live tree and advertisement again.
    service = {
        op = true,
        id = true,
        to = true,
        service = true,
        payload = true,
        request = true,
    },
}

-- Validate the complete plan before applying any of it.
local function valid(candidate: unknown, handles: { [string]: Handle }): boolean
    if type(candidate) ~= "table" then
        return false
    end
    local result = candidate :: { [string]: unknown }
    if not guest_plan.list(result.commands, 6) then
        return false
    end
    if not guest_plan.fields(result, PLAN_FIELDS) then
        return false
    end
    if result.accepted ~= nil and type(result.accepted) ~= "boolean" then
        return false
    end
    if result.replace ~= nil and type(result.replace) ~= "boolean" then
        return false
    end
    if
        result.status ~= nil
        and result.status ~= "idle"
        and result.status ~= "working"
        and result.status ~= "denied"
        and result.status ~= "fault"
        and result.status ~= "failsafe"
    then
        return false
    end
    if result.timer ~= nil and result.timer ~= false then
        if type(result.timer) ~= "table" then
            return false
        end
        local timer = result.timer :: { [string]: unknown }
        if
            not guest_plan.fields(timer, TIMER_FIELDS)
            or not guest_plan.token(timer.id)
            or not duration(timer.seconds)
        then
            return false
        end
    end
    local services = 0
    for _, value in result.commands :: { unknown } do
        if type(value) ~= "table" then
            return false
        end
        local command = value :: { [string]: unknown }
        if not guest_plan.token(command.id) or type(command.op) ~= "string" then
            return false
        end
        local allowed = COMMAND_FIELDS[command.op]
        if allowed == nil or not guest_plan.fields(command, allowed) then
            return false
        end
        local obj = if type(command.mac) == "string" then handles[command.mac] else nil
        if command.op ~= "service" and obj == nil then
            return false
        end
        if command.op == "open" or command.op == "close" or command.op == "toggle" then
            if obj == nil or sim.door.state(obj) == nil then
                return false
            end
        elseif command.op == "bolt" then
            if obj == nil or sim.door.state(obj) == nil or type(command.bolted) ~= "boolean" then
                return false
            end
        elseif command.op == "emergency" then
            if obj == nil or sim.door.state(obj) == nil or type(command.emergency) ~= "boolean" then
                return false
            end
        elseif command.op == "vent" then
            if obj == nil or sim.atmos.read(obj) == nil or type(command.on) ~= "boolean" then
                return false
            end
            if
                command.on
                and (
                    not guest_plan.finite(command.target, 0, 1000)
                    or (command.direction ~= "fill" and command.direction ~= "drain")
                )
            then
                return false
            end
        elseif command.op == "watch" then
            if
                obj == nil
                or sim.atmos.read(obj) == nil
                or not guest_plan.finite(command.target, 0, 1000)
                or (command.comparison ~= "at_least" and command.comparison ~= "below")
                or not duration(command.seconds)
            then
                return false
            end
        elseif command.op == "belt" then
            local link = if obj ~= nil then sim.link_state(obj) else nil
            if
                link == nil
                or link.class ~= belt.CLASS
                or type(command.running) ~= "boolean"
                or (command.reversed ~= nil and type(command.reversed) ~= "boolean")
            then
                return false
            end
        elseif command.op == "service" then
            services += 1
            if services > 1 then
                return false
            end
            if
                not address(command.to)
                or not guest_plan.token(command.service)
                or type(command.request) ~= "boolean"
                or command.payload == nil
            then
                return false
            end
            -- A turbine request is settled here by the service's own
            -- question, so a shape its rotor would refuse never sends.
            if
                command.service == turbine_service.SERVICE
                and not turbine_service.valid_request(command.payload)
            then
                return false
            end
        else
            return false
        end
    end
    return true
end

local function schedule(host: Handle, host_key: string, timer: (Timer | false)?): ()
    if timer == nil then
        return
    end
    for identity, row in timers do
        if not row.host.alive then
            timers[identity] = nil
        end
    end
    if timers[host_key] then
        timers[host_key].task:cancel()
        timers[host_key] = nil
    end
    if timer == false then
        sim.field.clear({ entity = host, key = CONTROLLER_TIMER_FIELD })
        return
    end
    local due = sim.tick() + deadline_ticks(timer.seconds)
    sim.field.set({
        entity = host,
        key = CONTROLLER_TIMER_FIELD,
        value = { id = timer.id, due = due },
    })
    local task = sim.spawn_task(host, function()
        local wait = due - sim.tick()
        sim.sleep(sim.seconds(if wait > 1 then wait else 1))
        timers[host_key] = nil
        local current = sim.field.get(host, CONTROLLER_TIMER_FIELD) :: { id: string, due: number }?
        if current and current.id == timer.id and current.due == due then
            sim.field.clear({ entity = host, key = CONTROLLER_TIMER_FIELD })
            controller.run(host, { kind = "timeout", id = current.id })
        end
    end)
    timers[host_key] = { host = host, task = task }
end

-- `voice` is set for a button event only (see `status`).
local function run_with_members(
    host: Handle,
    host_key: string,
    event: Event,
    voice: Voice?,
    handles: { [string]: Handle },
    rows: { MemberRow },
    directory: { ServiceDescriptor }
): boolean
    local result = program_slot.run(host, "controller", {
        event = event,
        devices = rows,
        directory = directory,
    }, { memory = true })
    -- An empty slot stops the cycle like a fault, but names the cause.
    if result.outcome == "empty" then
        fail(host, handles, "unprogrammed", voice)
        return false
    end
    if result.outcome ~= "ran" or not valid(result.value, handles) then
        fail(host, handles, "fault", voice)
        return false
    end
    local answer = result.value :: Plan
    if answer.status then
        status(host, answer.status, voice)
    end
    if answer.replace then
        device_queue.clear(host)
    end
    schedule(host, host_key, answer.timer)
    local device_commands: { Command } = {}
    for _, command in answer.commands do
        if command.op == "service" then
            local pending: PendingService = pending_services[host_key] or { host = host, active = nil }
            if pending.active ~= nil then
                -- A second request cannot be admitted while its native token
                -- is outstanding. Refuse it at the bridge boundary without
                -- re-entering the guest (which could request it again).
                status(host, "fault", voice)
            else
                command.send_token = controller_service.send_token()
                pending.active = command
            end
            pending_services[host_key] = pending
        elseif command.op == "vent" and not command.on then
            local clean: VentCommand = {
                op = "vent" :: "vent",
                mac = command.mac,
                id = command.id,
                on = false :: false,
                target = nil :: unknown,
                direction = nil :: unknown,
            }
            device_commands[#device_commands + 1] = clean
        else
            device_commands[#device_commands + 1] = command
        end
    end
    local pending = pending_services[host_key]
    if pending and pending.active ~= nil and pending.active.sent ~= true then
        local command = pending.active
        command.sent = true
        sim.link.send({
            subject = host,
            to = command.to,
            service = command.service,
            payload = command.payload,
            request = command.request,
            token = command.send_token,
        })
    end
    if #device_commands > 0 then
        if
            not device_queue.send(host, { kind = "device.commands", commands = device_commands })
        then
            fail(host, handles, "fault", voice)
        end
    end
    -- A latched seal stops the fans from the bridge: the guest's six
    -- slots are already full of leaves, and a sealed room must not keep
    -- pumping. Queued behind the leaves, never instead of them.
    if answer.status == "failsafe" then
        local halts = {}
        for mac, obj in handles do
            if sim.atmos.read(obj) then
                halts[#halts + 1] = { mac = mac, op = "vent", id = "failsafe", on = false }
            end
        end
        if #halts > 0 then
            if not device_queue.send(host, { kind = "device.commands", commands = halts }) then
                -- A full outbox drops the halt; retry behind the drain so a
                -- sealed room never keeps pumping on a missed send.
                local tries = 0
                sim.spawn_task(host, function()
                    while host.alive and tries < 5 do
                        sim.sleep(0.3)
                        tries += 1
                        if
                            device_queue.send(
                                host,
                                { kind = "device.commands", commands = halts }
                            )
                        then
                            break
                        end
                    end
                end)
            end
        end
    end
    return answer.accepted == true
end

local function run(host: Handle, event: Event, voice: Voice?): boolean
    local host_key = tostring(host)
    local service_state = pending_services[host_key]
    if
        event.kind == "timeout"
        and service_state
        and service_state.active
        and service_state.active.id == event.id
    then
        if not service_state.active.request then
            service_state.active = nil
            pending_services[host_key] = nil
        elseif service_state.active.token == nil then
            service_state.active.abandoned = true
        else
            service_state.active = nil
        end
    end
    return run_with_members(host, host_key, event, voice, members(host))
end
controller.run = run

type OrderDoor = (Handle, "open" | "close", string) -> DoorRefusal?

local function order_door(leaf: Handle, operation: "open" | "close", id: string): DoorRefusal?
    if operation == "open" then
        return sim.door.open({ subject = leaf, request_id = id })
    end
    return sim.door.close({ subject = leaf, request_id = id })
end

-- Latch support belongs to each receiving leaf. A well-formed order for
-- an absent latch completes here without entering the native order book.
local function order_latch(obj: Handle, id: string, latch: "bolted" | "emergency", on: boolean): ()
    local leaf = sim.door.state(obj)
    if leaf == nil or leaf.latches[latch] == nil then
        device_queue.completion(obj, {
            kind = "door",
            id = id,
            operation = "set_" .. latch,
            success = false,
            reason = "unsupported",
        })
    elseif sim.latch.set({ subject = obj, request_id = id, latch = latch, on = on }) == nil then
        device_queue.expect(obj, "latch", latch, id)
    end
end

-- A receiver can coordinate a hold with an order once the parent and the
-- entire command batch have passed the ordinary device checks.
function controller.device(ev: LinkMessageDonePayload, issue: OrderDoor?): ()
    local state = sim.link_state(ev.self)
    local p = ev.payload
    if
        state == nil
        or state.suspended
        or state.parent ~= ev.from
        or type(p) ~= "table"
        or p.kind ~= "device.commands"
        or type(p.commands) ~= "table"
        or #p.commands > 64
    then
        return
    end
    local commands = {}
    for _, value in p.commands :: { unknown } do
        if type(value) == "table" then
            local command = value :: { [string]: unknown }
            if command.mac == state.mac then
                commands[#commands + 1] = command
            end
        end
    end
    local handles = { [state.mac] = ev.self }
    if not valid({ commands = commands }, handles) then
        return
    end
    local send = issue or order_door
    for _, command in commands :: { DeviceCommand } do
        local obj = handles[command.mac]
        if command.op == "open" or command.op == "close" or command.op == "toggle" then
            local operation: "open" | "close"
            if command.op == "toggle" then
                local leaf = sim.door.state(obj)
                if leaf == nil then
                    continue
                end
                operation = if leaf.open then "close" else "open"
            else
                operation = command.op
            end
            if send(obj, operation, command.id) == nil then
                device_queue.expect(obj, "door", operation, command.id)
            end
        elseif command.op == "bolt" then
            order_latch(obj, command.id, "bolted", command.bolted)
        elseif command.op == "emergency" then
            order_latch(obj, command.id, "emergency", command.emergency)
        elseif command.op == "vent" then
            local values: { [string]: boolean | number | string | { string } } = { on = command.on }
            if command.on then
                values.target_kpa = command.target
                values.release_below_kpa = if command.direction == "fill" then command.target else 0
                values.siphon_above_kpa = if command.direction == "drain" then command.target else 1000
            end
            sim.property.set({ subject = obj, values = values })
        elseif command.op == "watch" then
            sim.atmos.watch_pressure({
                entity = obj,
                request_id = command.id,
                target_kpa = command.target,
                comparison = command.comparison,
                timeout_seconds = command.seconds,
            })
        elseif command.op == "belt" then
            belt.order(obj, command.running, command.reversed == true)
        end
    end
end

local function receive_one(ev: MessageEvent, payload: unknown, said: { [string]: boolean }): ()
    if type(payload) ~= "table" then
        return
    end
    local p = payload :: { [string]: unknown }
    if p.kind ~= "button" and p.kind ~= "door" and p.kind ~= "pressure" then
        return
    end
    local handles, rows, directory = members(ev.self)
    local sender = handles[ev.from]
    if sender == nil then
        return
    end
    local event: Event = { kind = p.kind, mac = ev.from }
    if p.kind == "button" then
        local sender_state = sim.link_state(sender)
        if
            sender_state == nil
            or sender_state.class ~= "control_button"
            or type(p.engineering) ~= "boolean"
            or not guest_plan.whole(p.sequence, 1, 9007199254740991)
        then
            return
        end
        local seen = sim.field.get(ev.self, CONTROLLER_REQUEST_FIELD) :: { SeenRequest }?
        local last_seq = 0
        if seen ~= nil then
            for _, entry in seen do
                if entry.mac == ev.from then
                    last_seq = entry.seq
                    break
                end
            end
        end
        local sequence = p.sequence :: number
        if sequence <= last_seq then
            return
        end
        event.sequence = sequence
        event.engineering = p.engineering
    elseif p.kind == "door" then
        if
            not sim.door.state(sender)
            or not guest_plan.token(p.id)
            or type(p.success) ~= "boolean"
            or (
                p.operation ~= "open"
                and p.operation ~= "close"
                and p.operation ~= "set_bolted"
                and p.operation ~= "set_emergency"
            )
        then
            return
        end
        event.id, event.success, event.operation = p.id :: string, p.success, p.operation
        if p.reason ~= nil then
            if
                p.reason ~= "unsupported"
                or p.success
                or (p.operation ~= "set_bolted" and p.operation ~= "set_emergency")
            then
                return
            end
            event.reason = "unsupported"
        end
    else
        if
            not sim.atmos.read(sender)
            or not guest_plan.token(p.id)
            or type(p.success) ~= "boolean"
        then
            return
        end
        event.id, event.success = p.id :: string, p.success
    end
    local sender_at = sender.tile
    local voice = if event.kind == "button" and sender_at ~= nil then { at = sender_at, said = said } else nil
    local accepted = run_with_members(ev.self, tostring(ev.self), event, voice, handles, rows, directory)
    if event.kind == "button" and accepted then
        local seen = sim.field.get(ev.self, CONTROLLER_REQUEST_FIELD) :: { SeenRequest }?
        local updated: { SeenRequest } = {}
        local replaced = false
        if seen ~= nil then
            for _, entry in seen do
                if handles[entry.mac] ~= nil then
                    if entry.mac == ev.from then
                        updated[#updated + 1] = { mac = ev.from, seq = event.sequence :: number }
                        replaced = true
                    else
                        updated[#updated + 1] = entry
                    end
                end
            end
        end
        if not replaced then
            updated[#updated + 1] = { mac = ev.from, seq = event.sequence :: number }
        end
        sim.field.set({ entity = ev.self, key = CONTROLLER_REQUEST_FIELD, value = updated })
    end
end

function controller.message(ev: MessageEvent): ()
    local p = ev.payload
    if ev.service ~= nil then
        -- Addressed traffic has its service name in the native occurrence,
        -- not in the portable payload. Present one bounded guest event for
        -- both delivery and private reply anchors.
        if not guest_plan.token(ev.service) or p == nil then
            return
        end
        local key = tostring(ev.self)
        local pending = pending_services[key]
        local active = pending and pending.active
        if
            active == nil
            or active.token == nil
            or ev.correlation == nil
            or active.token ~= ev.correlation
            or active.service ~= ev.service
            or active.to ~= ev.from
        then
            return
        end
        local payload: unknown = nil
        if active.service == turbine_service.SERVICE then
            local clean = turbine_service.sanitize_reply(p)
            if clean == nil then
                return
            end
            payload = clean
        else
            local fax_payload = type(p) == "table" and p or {}
            local expected = active.service == "fax.print" and "fax.printed"
                or (active.service == "fax.send" and "fax.sent" or nil)
            if fax_payload.kind ~= expected and fax_payload.kind ~= "fax.failed" then
                return
            end
            payload = fax_payload
        end
        if active.abandoned then
            pending.active = nil
            pending_services[key] = nil
            return
        end
        pending.active = nil
        pending_services[key] = nil
        run(ev.self, {
            kind = "service",
            service = ev.service,
            payload = payload,
            request_id = active.id,
        })
    elseif type(p) == "table" and (p.kind == "buttons" or p.kind == "completions") then
        local packet = p :: { [string]: unknown }
        if type(packet.events) ~= "table" or #packet.events > 16 then
            return
        end
        local events = packet.events :: { unknown }
        for _, request in events do
            if
                type(request) ~= "table"
                or (
                    request.kind ~= "button"
                    and request.kind ~= "door"
                    and request.kind ~= "pressure"
                )
            then
                return
            end
        end
        local said = {}
        for _, request in events do
            receive_one(ev, request, said)
        end
    else
        receive_one(ev, p, {})
    end
end

function controller.service_send_done(ev: LinkServiceSendDonePayload): ()
    if ev.self == nil or sim.disl.slot_program(ev.self, "controller") == nil then
        return
    end
    if not guest_plan.token(ev.service) or not guest_plan.token(ev.result) then
        return
    end
    local key = tostring(ev.self)
    local pending = pending_services[key]
    local active = pending and pending.active
    if
        active == nil
        or active.to ~= ev.to
        or active.service ~= ev.service
        or active.send_token == nil
        or active.send_token ~= ev.token
    then
        return
    end
    if active.abandoned then
        pending.active = nil
        pending_services[key] = nil
        return
    end
    if ev.result == "done" and ev.requested and ev.correlation ~= nil then
        active.token = ev.correlation
        return
    end
    if ev.result == "done" and not ev.requested and ev.service == turbine_service.SERVICE then
        return
    end
    if ev.result == "done" then
        pending.active = nil
        pending_services[key] = nil
        return
    end
    if ev.result ~= "done" then
        pending.active = nil
        pending_services[key] = nil
        local payload: unknown = if ev.service == turbine_service.SERVICE
            then turbine_service.failure_reply(active.payload)
            else { kind = "fax.failed" }
        run(ev.self, {
            kind = "service",
            service = ev.service,
            payload = payload,
            request_id = active.id,
        })
    end
end

-- A turbine request belongs to the one live controller send that owns its token.
function controller.is_service_request(sender: Handle, ev: LinkServiceDeliveryPayload): boolean
    local key = tostring(sender)
    local pending = pending_services[key]
    local active = pending and pending.active
    if not controller_service.matches(sender, ev, active) then
        return false
    end
    if active ~= nil and not active.request then
        pending_services[key] = nil
    end
    return true
end

function controller.door(ev: DoorOperationDonePayload, original_id: string?): ()
    local id = original_id or ev.request_id
    if not device_queue.settle(ev.subject, "door", ev.operation, id) then
        return
    end
    device_queue.completion(
        ev.subject,
        { kind = "door", id = id, operation = ev.operation, success = ev.success }
    )
end

-- Latch switches complete here. Programs hear one by its verb (`set_bolted`,
-- `set_emergency`), the device protocol reference/scripts/airlock.luau reads.
function controller.latch(ev: LatchSetDonePayload): ()
    local subject, latch, request_id = ev.subject, ev.latch, ev.request_id
    if subject == nil or latch == nil or request_id == nil then
        return
    end
    if not device_queue.settle(subject, "latch", latch, request_id) then
        return
    end
    local at = subject.tile
    if ev.success and latch == "bolted" and at ~= nil then
        sim.sound.play({
            at = at,
            sound = ev.on and "airlock_bolts_down" or "airlock_bolts_up",
        })
    end
    device_queue.completion(
        subject,
        { kind = "door", id = request_id, operation = "set_" .. latch, success = ev.success }
    )
end
function controller.pressure(ev: AtmosPressureTargetDonePayload): ()
    device_queue.completion(
        ev.entity,
        { kind = "pressure", id = ev.request_id, success = ev.success }
    )
end
function controller.press_button(button: Handle, actor: Handle): boolean
    -- Every press takes a number on the button; hosts dedupe per sender.
    local sequence = ((sim.field.get(button, BUTTON_SEQUENCE_FIELD) :: number?) or 0) + 1
    sim.field.set({ entity = button, key = BUTTON_SEQUENCE_FIELD, value = sequence })
    -- Nothing joined above, joined only by itself, or cut off: no program
    -- will ever answer this press.
    local state = sim.link_state(button)
    if state == nil or state.suspended or state.parent == nil or state.hardwired then
        sim.message.send({
            recipient = actor,
            message = sim.msg("lunatic/tfs:lib.controller.unanswered", {}),
        })
        return false
    end
    local queued = device_queue.button(button, {
        kind = "button",
        sequence = sequence,
        engineering = sim.access.check({
            actor = actor,
            requires = "station.engineering",
        }).allowed,
    })
    if not queued then
        sim.message.send({
            recipient = actor,
            message = sim.msg("lunatic/tfs:lib.controller.busy", {}),
        })
    end
    return queued
end

turbine_service.on_controller_request(controller.is_service_request)

return controller
