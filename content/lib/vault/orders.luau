-- One device tree, one deterministic choice of conveyor and one FIFO per lift.
local banks = require("@lib/vault/banks")
local stock = require("@lib/vault/stock")

local orders = {}

export type Order = {
    peer: EntityRef, serial: number, material: string, amount: number, importing: boolean,
    reserve: number, actor: EntityRef?, design: string?,
}
export type Job = { actor: Handle, design: string }
export type Ticket = { lift: Handle, serial: number }
export type Route = { lift: Handle, array: banks.Array }

orders.FEED = "lunatic/tfs:vault_feed"
export type Feed = { [string]: number }

local QUEUE = "lunatic/tfs:vault_orders"
local SEQUENCE = "lunatic/tfs:vault_serial"
local LIMIT = 16

function orders.online(machine: Handle): boolean
    if not machine.alive or machine.state == "panel_open" or not sim.is_powered(machine) then
        return false
    end
    local link = sim.link_state(machine)
    return link ~= nil and link.parent ~= nil and link.state == "online" and not link.suspended
end

-- link_tree is ordered by address. The first serving conveyor owns this endpoint.
function orders.find(machine: Handle, known: Route?): Route?
    if orders.online(machine) then
        for _, node in sim.query.link_tree(machine) do
            if node.prototype == "matter_conveyor" and orders.online(node) then
                if known and node == known.lift then
                    return known
                end
                local array = banks.scan(node)
                if #array.left.boxes + #array.right.boxes > 0 then
                    return { lift = node, array = array }
                end
            end
        end
    end
    return nil
end

function orders.list(lift: Handle): { Order }
    return sim.field.get(lift, QUEUE) or {}
end

function orders.index(ticket: Ticket): number?
    if ticket.lift.alive then
        for i, order in orders.list(ticket.lift) do
            if order.serial == ticket.serial then
                return i
            end
        end
    end
    return nil
end

function orders.clear(lift: Handle): ()
    sim.field.clear({ entity = lift, key = QUEUE })
end

function orders.remove(lift: Handle, queue: { Order }, index: number): ()
    table.remove(queue, index)
    if #queue > 0 then
        sim.field.set({ entity = lift, key = QUEUE, value = queue })
    else
        orders.clear(lift)
    end
end

-- A lathe offers only fresh intake. A manual ejection may have withdrawn
-- the offer before an earlier delivery takes the stock above the reserve.
function orders.deposit_size(order: Order, peer: Handle, held: number, promised: number): number
    local due = math.min(order.amount, held - promised - order.reserve)
    if order.reserve > 0 and due > 0 then
        local feed: Feed? = sim.field.get(peer, orders.FEED)
        local fresh = if feed then feed[order.material] or 0 else 0
        due = math.min(due, fresh - promised)
    end
    return math.max(0, due)
end

-- Only unpromised local stock can pay for a print before the conveyor moves.
function orders.spendable(machine: Handle, material: string, route: Route?): number
    local held = stock.count(machine, material)
    local promised = 0
    if route then
        for _, order in orders.list(route.lift) do
            if order.importing and order.material == material and sim.resolve(order.peer) == machine then
                promised += orders.deposit_size(order, machine, held, promised)
            end
        end
    end
    return held - promised
end

-- Project earlier reservations in order. Inbound deliveries can fill the
-- receiver, but never count as fresh intake for an automatic return trip.
function orders.append(
    route: Route, machine: Handle, material: string, amount: number,
    importing: boolean, reserve: number?, job: Job?
): Ticket?
    local lift, array = route.lift, route.array
    local queue = orders.list(lift)
    if #queue >= LIMIT or amount <= 0 or not stock.valid(material) then
        return nil
    end
    local room = array.left.room + array.right.room
    local available = banks.available(array, material)
    local held = stock.count(machine, material)
    local promised = 0
    for _, prior in queue do
        local delta = if prior.importing then prior.amount else -prior.amount
        if prior.material == material then
            if sim.resolve(prior.peer) == machine then
                if prior.importing then
                    delta = orders.deposit_size(prior, machine, held, promised)
                    promised += delta
                elseif not importing then
                    held -= delta
                end
            end
            available += delta
        end
        room -= delta
    end
    held -= promised
    if importing then
        amount = math.min(amount - promised, room, held - (reserve or 0))
        if amount <= 0 then
            return nil
        end
    elseif available < amount or held + amount > stock.ENDPOINT_CAP then
        return nil
    end
    local serial = (sim.field.get(lift, SEQUENCE) or 0) + 1
    queue[#queue + 1] = {
        peer = machine:ref(), serial = serial, material = material, amount = amount, importing = importing,
        reserve = reserve or 0, actor = if job then job.actor:ref() else nil, design = if job then job.design else nil,
    }
    if sim.field.set({ entity = lift, key = SEQUENCE, value = serial }) ~= nil
        or sim.field.set({ entity = lift, key = QUEUE, value = queue }) ~= nil then
        return nil
    end
    return { lift = lift, serial = serial }
end

function orders.register(): ()
    local fields: { [string]: string } = {}
    for _, id in stock.MATERIALS do
        fields[id] = "int?"
    end
    sim.define("entity_field", orders.FEED, { schema = { kind = "record", fields = fields } })
    sim.define("entity_field", QUEUE, {
        schema = {
            kind = "list", max_len = LIMIT,
            item = {
                kind = "record",
                fields = {
                    peer = "entity", serial = "int", material = "str", amount = "int", importing = "bool",
                    reserve = "int", actor = "entity?", design = "str?",
                },
            },
        },
    })
    sim.define("entity_field", SEQUENCE, { schema = "int" })
end

return orders
