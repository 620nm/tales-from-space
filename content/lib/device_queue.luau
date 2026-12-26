-- One paced sender per address, bounded independently of guest work.
export type Packet = {
    kind: string,
    events: { unknown }?,
    commands: unknown,
    parent: string?,
    interface: string?,
    endpoint_mac: string?,
}
type OrderEntry = {
    key: string,
    count: number,
    guest_id: string?,
    interface: string?,
    endpoint_mac: string?,
}

local OUTBOX_FIELD = "lunatic/tfs:device_outbox"
local SENDING_FIELD = "lunatic/tfs:device_sending"
local ORDERS_FIELD = "lunatic/tfs:device_orders"
local SEND_FIELDS = { OUTBOX_FIELD, SENDING_FIELD }

local device_queue = {}
function device_queue.clear(device: Handle): ()
    sim.field.clear({ entity = device, key = OUTBOX_FIELD })
end
-- A completion reaches every listener, so a device acts on one only when it
-- issued that order itself (docs/construction/scripted-doors.md): `expect`
-- records an order after its command is issued, `settle` consumes one. An
-- order is its family, its operation (a door verb or latch name) and its
-- request id; identical orders count, so each completion settles once.
-- The book is one entity field, so its encoded size (each key's bytes plus 8
-- per count) stays bounded with margin.
local MAX_ORDER_BOOK_BYTES = 3072
local MAX_ORDER_ENTRIES = 128
local ORDER_COUNT_BYTES = 8
local ORDER_SEQUENCE_FIELD = "lunatic/tfs:device_order_sequence"
local function order_key(family: string, operation: string, request_id: string): string
    return family .. "/" .. operation .. "/" .. request_id
end
function device_queue.request_id(device: Handle, guest_id: string): string
    local state = sim.link_state(device)
    if state == nil or state.interface == nil then
        return guest_id
    end
    local sequence = ((sim.field.get(device, ORDER_SEQUENCE_FIELD) :: number?) or 0) + 1
    if sequence >= 1000000000 then
        sequence = 1
    end
    sim.field.set({ entity = device, key = ORDER_SEQUENCE_FIELD, value = sequence })
    return "i/" .. state.mac .. "/" .. tostring(sequence)
end
function device_queue.expect(
    device: Handle,
    family: string,
    operation: string,
    request_id: string,
    parent: string?,
    guest_id: string?
): ()
    local state = sim.link_state(device)
    if state == nil or state.parent ~= parent then
        return
    end
    local orders: { OrderEntry } = (sim.field.get(device, ORDERS_FIELD) :: { OrderEntry }?) or {}
    local key = order_key(family, operation, request_id) .. "/" .. (parent or "")
    local original_id = guest_id or request_id
    local bytes = #key + #original_id + #(state.interface or "") + #state.mac + ORDER_COUNT_BYTES
    local count = #orders
    local found_index: number? = nil
    for index, entry in orders do
        bytes +=
            #entry.key
            + #(entry.guest_id or "")
            + #(entry.interface or "")
            + #(entry.endpoint_mac or "")
            + ORDER_COUNT_BYTES
        if entry.key == key then
            found_index = index
        end
    end
    if bytes > MAX_ORDER_BOOK_BYTES or (found_index == nil and count >= MAX_ORDER_ENTRIES) then
        sim.ledger.record({
            kind = "lunatic/tfs:device_orders_dropped",
            fields = { device = device, dropped = count },
        })
        orders = {}
        found_index = nil
    end
    if found_index ~= nil then
        orders[found_index] = {
            key = key,
            count = orders[found_index].count + 1,
            guest_id = original_id,
            interface = state.interface,
            endpoint_mac = state.mac,
        }
    else
        orders[#orders + 1] = {
            key = key,
            count = 1,
            guest_id = original_id,
            interface = state.interface,
            endpoint_mac = state.mac,
        }
    end
    sim.field.set({ entity = device, key = ORDERS_FIELD, value = orders })
end
function device_queue.settle(
    device: Handle,
    family: string,
    operation: string,
    request_id: string,
    parent: string?
): string?
    local state = sim.link_state(device)
    if state == nil or state.parent ~= parent then
        return nil
    end
    local orders = sim.field.get(device, ORDERS_FIELD) :: { OrderEntry }?
    if orders == nil then
        return nil
    end
    local key = order_key(family, operation, request_id) .. "/" .. (parent or "")
    local found_index: number? = nil
    for index, entry in orders do
        if entry.key == key then
            found_index = index
            break
        end
    end
    if found_index == nil then
        return nil
    end
    local order = orders[found_index]
    if order.interface ~= state.interface or order.endpoint_mac ~= state.mac then
        return nil
    end
    local guest_id = order.guest_id or request_id
    local held = order.count
    if held > 1 then
        orders[found_index] = {
            key = key,
            count = held - 1,
            guest_id = guest_id,
            interface = order.interface,
            endpoint_mac = order.endpoint_mac,
        }
    else
        table.remove(orders, found_index)
    end
    sim.field.set({ entity = device, key = ORDERS_FIELD, value = orders })
    return guest_id
end
local function send_with_queue(
    device: Handle,
    payload: Packet,
    queue: { Packet },
    sending: boolean?
): boolean
    if #queue >= 4 then
        return false
    end
    local is_sending = sending
    if is_sending == nil then
        is_sending = sim.field.get(device, SENDING_FIELD) == true
    end
    queue[#queue + 1] = payload
    sim.field.set({ entity = device, key = OUTBOX_FIELD, value = queue })
    if is_sending then
        return true
    end
    sim.field.set({ entity = device, key = SENDING_FIELD, value = true })
    sim.spawn_task(device, function()
        while device.alive do
            local pending = (sim.field.get(device, OUTBOX_FIELD) :: { Packet }?) or {}
            if #pending == 0 then
                break
            end
            local first = table.remove(pending, 1)
            sim.field.set({ entity = device, key = OUTBOX_FIELD, value = pending })
            if first then
                local state = if first.parent ~= nil then sim.link_state(device) else nil
                if
                    first.parent == nil
                    or (
                        state ~= nil
                        and not state.suspended
                        and state.parent == first.parent
                        and state.interface == first.interface
                        and state.mac == first.endpoint_mac
                    )
                then
                    sim.link.emit({
                        subject = device,
                        payload = { kind = first.kind, events = first.events, commands = first.commands },
                    })
                end
            end
            -- A 0.3 s pace leaves headroom below the four-per-second native cap.
            sim.sleep(0.3)
        end
        if device.alive then
            sim.field.clear({ entity = device, key = SENDING_FIELD })
        end
    end)
    return true
end

local function packet(payload: Packet, parent: string?, state: LinkState?): Packet
    return {
        kind = payload.kind,
        events = payload.events,
        commands = payload.commands,
        parent = parent,
        interface = if state ~= nil then state.interface else nil,
        endpoint_mac = if state ~= nil then state.mac else nil,
    }
end

local function send(device: Handle, payload: Packet, parent: string?): boolean
    local state = if parent ~= nil then sim.link_state(device) else nil
    if parent ~= nil and (state == nil or state.suspended or state.parent ~= parent) then
        return false
    end
    local wrapped = packet(payload, parent, state)
    local fields = sim.field.read(device, SEND_FIELDS)
    local queue = (fields[OUTBOX_FIELD] :: { Packet }?) or {}
    return send_with_queue(device, wrapped, queue, fields[SENDING_FIELD] == true)
end
device_queue.send = send

local function batch(device: Handle, kind: string, event: unknown, parent: string?): boolean
    local state = if parent ~= nil then sim.link_state(device) else nil
    if parent ~= nil and (state == nil or state.suspended or state.parent ~= parent) then
        return false
    end
    local interface = if state ~= nil then state.interface else nil
    local endpoint_mac = if state ~= nil then state.mac else nil
    local queue = sim.field.get(device, OUTBOX_FIELD) :: { Packet }?
    if queue ~= nil then
        for _, pending in queue do
            if
                pending.kind == kind
                and pending.parent == parent
                and pending.interface == interface
                and pending.endpoint_mac == endpoint_mac
                and pending.events
            then
                if #pending.events >= 16 then
                    return false
                end
                pending.events[#pending.events + 1] = event
                sim.field.set({ entity = device, key = OUTBOX_FIELD, value = queue })
                return true
            end
        end
    end
    local pending = queue or {}
    return send_with_queue(
        device,
        packet({ kind = kind, events = { event }, commands = nil }, parent, state),
        pending,
        nil
    )
end
function device_queue.button(device: Handle, request: unknown, parent: string?): boolean
    return batch(device, "buttons", request, parent)
end
function device_queue.completion(device: Handle, event: unknown, parent: string?): boolean
    return batch(device, "completions", event, parent)
end
return device_queue
