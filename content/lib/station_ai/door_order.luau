-- Authorizes one current remote door motor or latch order at the leaf.
local door_order = {}

export type MotorOperation = "open" | "close"

type LatchName = "bolted" | "emergency"
type DoorOrder = {
    actor: EntityRef,
    tick: number,
    operation: MotorOperation | "set_latch",
    request_id: string,
    latch: LatchName?,
    on: boolean?,
}

local ORDER = "lunatic/tfs:station_ai_door_order"
door_order.OPEN = "lunatic/tfs:station_ai:door_open"
door_order.CLOSE = "lunatic/tfs:station_ai:door_close"
door_order.LATCH = "lunatic/tfs:station_ai:door_latch"

local on_refused: ((leaf: Handle) -> ())? = nil
-- The request each leaf took from the console and has not answered yet. A guest
-- program may send a door order under the same words, so words prove nothing.
local awaiting: { [string]: string } = {}

-- The console or switch has resolved the operator and the linked member.
-- Only the attributed order between set and clear may use this permission.
function door_order.register(): ()
    sim.define("entity_field", ORDER, {
        schema = {
            kind = "record",
            fields = {
                actor = "entity",
                tick = "int",
                operation = { kind = "enum", values = { "open", "close", "set_latch" } },
                request_id = { kind = "str", max_bytes = 64 },
                latch = { kind = "enum", values = { "bolted", "emergency" }, optional = true },
                on = "bool?",
            },
        },
        replicate = "server",
    })
end

-- Names the one listener for an order the leaf took and then refused.
function door_order.listen(listener: (leaf: Handle) -> ()): ()
    on_refused = listener
end

-- A leaf judges power, latches, damage and bodies in the way only when it
-- applies an order, so each door fixture hands its completions here.
function door_order.settled(leaf: Handle?, request_id: string?, success: boolean): ()
    if leaf == nil or request_id == nil or awaiting[tostring(leaf)] ~= request_id then
        return
    end
    awaiting[tostring(leaf)] = nil
    if not success and on_refused ~= nil then
        on_refused(leaf)
    end
end

function door_order.authorizes(ev: AccessPermissionPayload): boolean
    local order: DoorOrder? = sim.field.get(ev.subject, ORDER)
    if order == nil or order.tick ~= sim.tick() or ev.actor == nil then
        return false
    end
    if sim.resolve(order.actor) ~= ev.actor then
        return false
    end
    if order.operation == "open" or order.operation == "close" then
        return ev.operation == order.operation
    end
    if
        order.operation ~= "set_latch"
        or (order.latch ~= "bolted" and order.latch ~= "emergency")
        or order.on == nil
    then
        return false
    end
    return ev.operation == "set_latch"
        and order.latch == ev.latch
        and order.on == ev.on
        and order.request_id == ev.request_id
end

-- The linked controller orders without a holder. A wired switch names
-- its operator and checks the leaf's access. A bump has no switch grant.
function door_order.remote_permission(ev: AccessPermissionPayload): { allowed: boolean }
    return { allowed = ev.actor == nil or (ev.allowed and door_order.authorizes(ev)) }
end

function door_order.motor(
    subject: Handle,
    actor: Handle,
    operation: MotorOperation,
    request_id: string
): boolean
    local order: DoorOrder = {
        actor = actor:ref(),
        tick = sim.tick(),
        operation = operation,
        request_id = request_id,
        latch = nil,
        on = nil,
    }
    if sim.field.set({ entity = subject, key = ORDER, value = order }) ~= nil then
        return false
    end
    local refused = if operation == "close"
        then sim.door.close({ subject = subject, actor = actor, request_id = request_id })
        else sim.door.open({ subject = subject, actor = actor, request_id = request_id })
    sim.field.clear({ entity = subject, key = ORDER })
    if refused == nil then
        awaiting[tostring(subject)] = request_id
    end
    return refused == nil
end

function door_order.latch(
    subject: Handle,
    actor: Handle,
    latch: LatchName,
    on: boolean,
    request_id: string
): boolean
    local order: DoorOrder = {
        actor = actor:ref(),
        tick = sim.tick(),
        operation = "set_latch",
        request_id = request_id,
        latch = latch,
        on = on,
    }
    if sim.field.set({ entity = subject, key = ORDER, value = order }) ~= nil then
        return false
    end
    local refused = sim.latch.set({
        subject = subject,
        latch = latch,
        on = on,
        request_id = request_id,
        actor = actor,
    })
    sim.field.clear({ entity = subject, key = ORDER })
    if refused == nil then
        awaiting[tostring(subject)] = request_id
    end
    return refused == nil
end

return door_order
