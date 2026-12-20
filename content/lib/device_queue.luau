-- One paced sender per address, bounded independently of guest work.
export type Packet = { kind: string, events: { unknown }?, commands: unknown }
type OrderEntry = { key: string, count: number }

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
local function order_key(family: string, operation: string, request_id: string): string
    return family .. "/" .. operation .. "/" .. request_id
end
function device_queue.expect(
    device: Handle,
    family: string,
    operation: string,
    request_id: string
): ()
    local orders: { OrderEntry } = (sim.field.get(device, ORDERS_FIELD) :: { OrderEntry }?) or {}
    local key = order_key(family, operation, request_id)
    local bytes = #key + ORDER_COUNT_BYTES
    local count = #orders
    local found_index: number? = nil
    for index, entry in orders do
        bytes += #entry.key + ORDER_COUNT_BYTES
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
        orders[found_index] = { key = key, count = orders[found_index].count + 1 }
    else
        orders[#orders + 1] = { key = key, count = 1 }
    end
    sim.field.set({ entity = device, key = ORDERS_FIELD, value = orders })
end
function device_queue.settle(
    device: Handle,
    family: string,
    operation: string,
    request_id: string
): boolean
    local orders = sim.field.get(device, ORDERS_FIELD) :: { OrderEntry }?
    if orders == nil then
        return false
    end
    local key = order_key(family, operation, request_id)
    local found_index: number? = nil
    for index, entry in orders do
        if entry.key == key then
            found_index = index
            break
        end
    end
    if found_index == nil then
        return false
    end
    local held = orders[found_index].count
    if held > 1 then
        orders[found_index] = { key = key, count = held - 1 }
    else
        table.remove(orders, found_index)
    end
    sim.field.set({ entity = device, key = ORDERS_FIELD, value = orders })
    return true
end
local function send(device: Handle, payload: Packet): boolean
    local fields = sim.field.read(device, SEND_FIELDS)
    local queue = (fields[OUTBOX_FIELD] :: { Packet }?) or {}
    if #queue >= 4 then
        return false
    end
    queue[#queue + 1] = payload
    sim.field.set({ entity = device, key = OUTBOX_FIELD, value = queue })
    if fields[SENDING_FIELD] == true then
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
                sim.link.emit({ subject = device, payload = first })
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
device_queue.send = send
local function batch(device: Handle, kind: string, event: unknown): boolean
    local queue = sim.field.get(device, OUTBOX_FIELD) :: { Packet }?
    if queue ~= nil then
        for _, packet in queue do
            if packet.kind == kind and packet.events then
                if #packet.events >= 16 then
                    return false
                end
                packet.events[#packet.events + 1] = event
                sim.field.set({ entity = device, key = OUTBOX_FIELD, value = queue })
                return true
            end
        end
    end
    return send(device, { kind = kind, events = { event } })
end
function device_queue.button(device: Handle, request: unknown): boolean
    return batch(device, "buttons", request)
end
function device_queue.completion(device: Handle, event: unknown): boolean
    return batch(device, "completions", event)
end
return device_queue
