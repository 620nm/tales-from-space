local controller = require("@lib/controller")

local content = { id = "airlock" }

local CLICK = "lunatic/tfs:airlock/click"
local CROWBAR = "lunatic/tfs:crowbar"

-- Only unforced orders can satisfy a controller request, even if IDs collide.
local function door_done(ev: DoorOperationDonePayload): ()
    if ev.forced then
        local actor = ev.actor
        if ev.request_id == CROWBAR and ev.operation == "open" and ev.success and ev.open and actor ~= nil then
            sim.message.send({
                recipient = actor,
                message = sim.msg("lunatic/tfs:items.crowbar.the_door_gives_way", {}),
            })
        end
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

-- The leaf's access policy over the engine's default verdict. A device
-- command carries no actor, and the host's policy is its gate
-- (docs/scripting/controllers.md); a hand, bumping or clicking, keeps the
-- engine's answer.
local function permitted(actor: Handle?, allowed: boolean): boolean
    return actor == nil or allowed
end

if sim ~= nil then
    local def = sim.define("behavior", "lunatic/tfs:airlock", { prototype = content.id })
    def:handle("link.message.done", { kind = "react" }, controller.device)
    def:handle("door.operation.done", { kind = "react" }, door_done)
    def:handle("latch.set.done", { kind = "react" }, controller.latch)
    -- A transform must return a table; falling off the end faults it.
    def:handle("access.permission", { kind = "transform" }, function(ev)
        return { allowed = permitted(ev.actor, ev.allowed) }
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
