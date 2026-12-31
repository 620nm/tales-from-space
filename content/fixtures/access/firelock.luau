-- tg code/game/machinery/doors/firedoor.dm:6-24,530-531,725-729.
local alarm = require("@lib/access/firelock_alarm")
local controller = require("@lib/controller")
local door_crush = require("@lib/door_crush")
local door_order = require("@lib/station_ai/door_order")
local pry = require("@lib/access/firelock_pry")

local content = { id = "firelock" }
local CONTROL = "lunatic/tfs:firelock/device/"

-- Even a guest that copies the alarm's request id gets its own completion.
local function controlled(leaf: Handle, motion: DoorMotion, id: string): DoorRefusal?
    if motion == "close" then
        return sim.door.close({ subject = leaf, request_id = CONTROL .. id })
    end
    return sim.door.open({ subject = leaf, request_id = CONTROL .. id })
end

local function completed(ev: DoorOperationDonePayload): ()
    door_order.settled(ev.subject, ev.request_id, ev.success)
    alarm.completed(ev)
    pry.done(ev)
    if ev.request_id:sub(1, #CONTROL) == CONTROL then
        controller.door(ev, ev.request_id:sub(#CONTROL + 1))
    end
end

if sim ~= nil then
    sim.define("message", alarm.ALARM_IN_AREA, { placeholders = { "area" } })
    sim.define("entity_field", pry.HOLD, {
        schema = { kind = "record", fields = { actor = "entity?", until_tick = "int?" } },
        replicate = "server",
    })
    sim.define("entity_field", alarm.REOPEN, { schema = "bool", replicate = "server" })
    sim.define("entity_field", alarm.ORDER, {
        schema = {
            kind = "record",
            fields = {
                parent = { kind = "str", max_bytes = 32 },
                motion = {
                    kind = "optional",
                    inner = { kind = "enum", values = { "open", "close" } },
                },
                current = "bool",
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", alarm.SIDES, {
        schema = {
            kind = "record",
            fields = { side_a = "str?", side_b = "str?" },
        },
        replicate = "server",
    })
    local check = sim.define("timer", alarm.RECHECK, { scope = "entity", keyed = true })
    check:handle("timer.fire", { kind = "react" }, alarm.recheck)
    local sound = sim.define("timer", alarm.SIREN, { scope = "entity" })
    sound:handle("timer.fire", { kind = "react" }, alarm.siren)

    for _, id in { content.id, "firelock_edge" } do
        local def = sim.define("behavior", "lunatic/tfs:" .. id, { prototype = id })
        def:handle("link.message.done", { kind = "react" }, function(ev: LinkMessageDonePayload)
            controller.device(ev, controlled)
        end)
        def:handle("link.accept.done", { kind = "react" }, alarm.accepted)
        def:handle("link.release.done", { kind = "react" }, alarm.released)
        def:handle("entity.initialize.done", { kind = "react" }, alarm.initialize)
        def:handle("access.permission", { kind = "transform" }, door_order.remote_permission)
        def:handle("door.operation.done", { kind = "react" }, completed)
        def:handle("interaction.use", { kind = "replace", route = "interact" }, pry.use)
        if id == content.id then
            def:handle("door.rest", { kind = "react" }, door_crush.at_rest)
        end
    end
end

return content
