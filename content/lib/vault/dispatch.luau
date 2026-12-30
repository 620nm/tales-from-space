-- A conveyor owns one FIFO. Stock stays in the source until both plays finish.
local banks = require("@lib/vault/banks")
local motion = require("@lib/vault/motion")
local catalog = require("@lib/vault/catalog")
local operator = require("@lib/vault/operator")
local orders = require("@lib/vault/orders")
local stock = require("@lib/vault/stock")

local dispatch = {}

type Transfer = { serial: number, stage: number, side: string, waiting: number, deadline: number }
type Delivered = (Handle, string, number) -> ()

local ACTIVE = "lunatic/tfs:vault_transfer"
local RECEIVER = "lunatic/tfs:vault_receiver"
local DESTINATION = "lunatic/tfs:vault_deposit_lift"

local function shift(lift: Handle, queue: { orders.Order }): ()
    sim.field.clear({ entity = lift, key = ACTIVE })
    orders.remove(lift, queue, 1)
end

local function ready(
    order: orders.Order, lift: Handle, known: orders.Route?, side: string?
): (Handle?, banks.Plan?)
    local peer = sim.resolve(order.peer)
    local route = if peer then orders.find(peer, known) else nil
    if not peer or not route or route.lift ~= lift then
        return nil, nil
    end
    -- A shortfall belongs to a particular operator and a fitted design.
    -- They can change even during the last few frames of the teleport.
    if order.design then
        local actor = if order.actor then sim.resolve(order.actor) else nil
        if not actor or not operator.allowed(actor, peer) or not sim.entity.in_reach(actor, peer, actor)
            or not catalog.get(peer, order.design) then
            return nil, nil
        end
    end
    local held = stock.count(peer, order.material)
    local quantity = order.amount
    if order.importing then
        quantity = orders.deposit_size(order, peer, held, 0)
    elseif held + quantity > stock.ENDPOINT_CAP then
        return nil, nil
    end
    return peer, banks.plan(route.array, order.importing, order.material, quantity, side)
end

local function play(lift: Handle, order: orders.Order, side: string, stage: number): boolean
    local phase = if order.importing
        then (if stage == 1 then "import" else "store_" .. side)
        else (if stage == 1 then "fetch_" .. side else "export")
    local active: Transfer = {
        serial = order.serial, stage = stage, side = side, waiting = 0,
        deadline = sim.tick() + sim.ticks(6),
    }
    return sim.field.set({ entity = lift, key = ACTIVE, value = active }) == nil
        and motion.play(lift, phase .. "_" .. order.material, 2 * order.serial + stage)
end

function dispatch.wake(lift: Handle, current: banks.Array?): ()
    if not lift.alive then
        return
    end
    local online = orders.online(lift)
    local array = current or banks.scan(lift)
    local room = array.left.room + array.right.room > 0
    local active: Transfer? = sim.field.get(lift, ACTIVE)
    local queue = orders.list(lift)
    if not online or #array.left.boxes + #array.right.boxes == 0 then
        -- Drop disconnected reservations. Fresh intake stays at its source
        -- and the receiver will offer it again once a route is restored.
        if active then
            sim.field.clear({ entity = lift, key = ACTIVE })
        end
        if #queue > 0 then
            orders.clear(lift)
        end
        motion.refresh(lift, online, room, false)
        return
    end
    if active and sim.tick() >= active.deadline then
        shift(lift, queue)
        active = nil
    end
    if not motion.refresh(lift, online, room, active ~= nil) or active then
        return
    end
    local known: orders.Route = { lift = lift, array = array }
    for _ = 1, #queue do
        local order = queue[1]
        local _, plan = ready(order, lift, known)
        if plan and play(lift, order, plan.side, 1) then
            return
        end
        shift(lift, queue)
    end
end

-- Keep the deposit destination through a power cut. A wrench can release
-- stock even while the machine cannot discover its conveyor on the wire.
local function destination(machine: Handle): Handle?
    local ref: EntityRef? = sim.field.get(machine, DESTINATION)
    return if ref then sim.resolve(ref) else nil
end

local function trim(lift: Handle, machine: Handle, material: string?): ()
    if orders.trim(lift, machine, material) then
        sim.field.clear({ entity = lift, key = ACTIVE })
        dispatch.wake(lift)
    end
end

function dispatch.spent(machine: Handle, material: string): ()
    local lift = destination(machine)
    if lift then
        trim(lift, machine, material)
    end
end

function dispatch.submit(
    machine: Handle, material: string, amount: number, importing: boolean,
    route: orders.Route?, reserve: number?, job: orders.Job?
): orders.Ticket?
    local path = route or orders.find(machine)
    if not path then
        return nil
    end
    if importing then
        local prior = destination(machine)
        if prior ~= path.lift then
            if prior then
                trim(prior, machine, nil)
            end
            if sim.field.set({ entity = machine, key = DESTINATION, value = path.lift }) then
                return nil
            end
        end
    end
    local ticket = orders.append(path, machine, material, amount, importing, reserve, job)
    if ticket and #orders.list(path.lift) == 1 then
        dispatch.wake(path.lift, path.array)
    end
    return ticket
end

function dispatch.cancel(ticket: orders.Ticket): ()
    local index = orders.index(ticket)
    if index then
        local lift = ticket.lift
        orders.remove(lift, orders.list(lift), index)
        if index == 1 then
            sim.field.clear({ entity = lift, key = ACTIVE })
            dispatch.wake(lift)
        end
    end
end

-- A single completion handler validates every leg against one fresh scan
-- before issuing the native, quantity-conserving store transfers.
function dispatch.played(ev: RigPlayDonePayload): ()
    local lift = ev.subject
    if not lift or not lift.alive then
        return
    end
    local active: Transfer? = sim.field.get(lift, ACTIVE)
    if not active or active.waiting > 0 or ev.token ~= 2 * active.serial + active.stage then
        return
    end
    local queue = orders.list(lift)
    local order = queue[1]
    if ev.result == "done" then
        local side = if order.importing and active.stage == 1 then nil else active.side
        local peer, plan = ready(order, lift, nil, side)
        if peer and plan then
            if active.stage == 1 then
                if play(lift, order, plan.side, 2) then
                    return
                end
            elseif sim.field.set({ entity = peer, key = RECEIVER, value = lift }) == nil then
                for _, leg in plan.legs do
                    local refusal = sim.resources.transfer({
                        from = if order.importing then peer else leg.box,
                        to = if order.importing then leg.box else peer,
                        resource = order.material,
                        amount = leg.amount,
                        reason = "vault_transfer",
                        token = { vault = order.serial, importing = order.importing },
                    })
                    if refusal == nil then
                        active.waiting += 1
                    end
                end
                if active.waiting > 0 then
                    sim.field.set({ entity = lift, key = ACTIVE, value = active })
                    return
                end
            end
        end
    end
    shift(lift, queue)
    dispatch.wake(lift)
end

local function transferred(ev: ResourcesTransferDonePayload, delivered: Delivered): ()
    local token = ev.token
    if type(token) ~= "table" or type(token.vault) ~= "number" then
        return
    end
    local peer = if token.importing then ev.from else ev.to
    if not peer or not peer.alive then
        return
    end
    local ref: EntityRef? = sim.field.get(peer, RECEIVER)
    local lift = if ref then sim.resolve(ref) else nil
    if not lift or not lift.alive then
        return
    end
    local active: Transfer? = sim.field.get(lift, ACTIVE)
    if active and active.serial == token.vault and active.waiting > 0 then
        if token.importing and ev.result == "done" and ev.amount > 0 and ev.resource then
            delivered(peer, ev.resource, ev.amount)
        end
        active.waiting -= 1
        if active.waiting == 0 then
            sim.field.clear({ entity = peer, key = RECEIVER })
            shift(lift, orders.list(lift))
            motion.spend(lift)
            dispatch.wake(lift)
        else
            sim.field.set({ entity = lift, key = ACTIVE, value = active })
        end
    end
end

function dispatch.register(delivered: Delivered): ()
    orders.register()
    sim.define("entity_field", ACTIVE, {
        schema = {
            kind = "record",
            fields = { serial = "int", stage = "int", side = "str", waiting = "int", deadline = "int" },
        },
    })
    sim.define("entity_field", RECEIVER, { schema = "entity" })
    sim.define("entity_field", DESTINATION, { schema = "entity" })
    motion.register(function(lift: Handle)
        dispatch.wake(lift)
    end)
    sim.handle("resources.transfer.done", { kind = "react" }, function(ev: ResourcesTransferDonePayload)
        transferred(ev, delivered)
    end)
end

return dispatch
