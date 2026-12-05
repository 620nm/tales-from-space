local controller = require("@lib/controller")

local content = { id = "airlock" }

-- The leaf's access policy over the engine's default verdict. A command
-- carries no actor, and the host's policy is its gate
-- (docs/scripting/controllers.md); a hand keeps the engine's answer.
local function permitted(actor: Handle?, allowed: boolean): boolean
    return actor == nil or allowed
end

if sim ~= nil then
    local def = sim.define("behavior", "lunatic/tfs:airlock", { prototype = content.id })
    def:handle("link.message.done", { kind = "react" }, controller.device)
    def:handle("door.operation.done", { kind = "react" }, controller.door)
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
            local req = sim.access.requirement_of(ev.subject)
            local requires: string | AccessRequirement =
                if req ~= nil and req.door ~= nil then req.door else ""
            -- `sim.access.check` is the default answer alone; the click
            -- applies this leaf's own policy to it with the clicking actor.
            local verdict = sim.access.check({
                actor = ev.actor,
                requires = requires,
                subject = ev.subject,
                operation = if state.open then "close" else "open",
            })
            if not permitted(ev.actor, verdict.allowed) then
                if not state.open then
                    sim.ledger.record({
                        kind = "lunatic/tfs:door_denied",
                        fields = { door = ev.subject, actor = ev.actor },
                    })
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
