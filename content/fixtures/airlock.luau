local controller = require("@lib/controller")
local door_pry = require("@lib/access/door_pry")
local door_order = require("@lib/station_ai/door_order")

local content = { id = "airlock" }

local CLICK = "lunatic/tfs:airlock/click"

-- Only unforced orders can satisfy a controller request, even if IDs collide.
local function door_done(ev: DoorOperationDonePayload): ()
    door_order.settled(ev.subject, ev.request_id, ev.success)
    if ev.forced then
        door_pry.done(ev)
        return
    end
    if ev.request_id == CLICK then
        if ev.reason == "denied" and ev.operation == "open" and ev.actor ~= nil then
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg("lunatic/tfs:entity.airlock.access_denied", {}),
            })
        end
        return
    end
    controller.door(ev)
end

local function permitted(actor: Handle?, allowed: boolean): boolean
    return actor == nil or allowed
end

if sim ~= nil then
    local def = sim.define("behavior", "lunatic/tfs:airlock", { prototype = content.id })
    def:handle("link.message.done", { kind = "react" }, controller.device)
    def:handle("door.operation.done", { kind = "react" }, door_done)
    def:handle("latch.set.done", { kind = "react" }, function(ev: LatchSetDonePayload)
        door_order.settled(ev.subject, ev.request_id, ev.success)
        controller.latch(ev)
    end)
    -- A transform must return a table; falling off the end faults it.
    def:handle("access.permission", { kind = "transform" }, function(ev)
        return { allowed = permitted(ev.actor, ev.allowed) or door_order.authorizes(ev) }
    end)
    def:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload)
            local state = sim.door.state(ev.subject)
            if state == nil or state.moving or state.latches.bolted then
                return { replaced = false }
            end
            if not state.powered then
                if ev.implement ~= nil then
                    return { replaced = false }
                end
                sim.message.send({
                    recipient = ev.actor,
                    message = sim.msg("lunatic/tfs:entity.airlock.unpowered", {}),
                })
                return true
            end
            if state.open then
                sim.door.close({ subject = ev.subject, request_id = CLICK, actor = ev.actor })
            else
                sim.door.open({ subject = ev.subject, request_id = CLICK, actor = ev.actor })
            end
            return true
        end
    )
end
return content
