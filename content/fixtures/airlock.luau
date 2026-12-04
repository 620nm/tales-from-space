local controller = require("@lib/controller")

local content = { id = "airlock" }
if sim ~= nil then
    local def = sim.define("behavior", "lunatic/tfs:airlock", { prototype = content.id })
    def:handle("link.message.done", { kind = "react" }, controller.device)
    def:handle("door.operation.done", { kind = "react" }, controller.door)
    def:handle("latch.set.done", { kind = "react" }, controller.latch)
    -- A command carries no actor, and the host's policy is its gate
    -- (docs/scripting/controllers.md). A hand keeps the engine's answer.
    -- A transform must return a table; falling off the end faults it.
    def:handle("access.permission", { kind = "transform" }, function(ev)
        return { allowed = ev.actor == nil or ev.allowed }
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
            local req = sim.access.requirement_of(ev.subject)
            local requires: string | AccessRequirement =
                if req ~= nil and req.door ~= nil then req.door else ""
            local verdict = sim.access.check({
                actor = ev.actor,
                requires = requires,
                subject = ev.subject,
                operation = if state.open then "close" else "open",
            })
            if not verdict.allowed then
                if not state.open then
                    sim.message.send({
                        recipient = ev.actor,
                        message = sim.msg("lunatic/tfs:entity.airlock.access_denied", {}),
                    })
                    return true
                end
                return { replaced = false }
            end
            if state.open then
                sim.door.close({
                    subject = ev.subject,
                    request_id = "lunatic/tfs:airlock/click",
                })
            else
                sim.door.open({
                    subject = ev.subject,
                    request_id = "lunatic/tfs:airlock/click",
                })
            end
            return true
        end
    )
end
return content
