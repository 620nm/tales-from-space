-- Only the deck hatch has controls. The shaft and head belong to it.
local intake = require("@lib/process/intake")
local monitor = require("@lib/process/intake_monitor")

local content = { id = "intake" }

local function use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    if ev.canceled or ev.implement ~= nil or ev.gesture ~= "primary" or ev.at ~= ev.subject.tile then
        return { replaced = false }
    end
    monitor.open(ev.subject, ev.actor)
    return true
end

if sim ~= nil then
    sim.define("entity_field", intake.AUTOMATIC, { schema = "bool", replicate = "server" })
    local travel = sim.define("timer", intake.TIMER, { scope = "entity", payload_schema = "stroke:string(32)" })
    travel:handle("timer.fire", { kind = "react" }, intake.on_timer_fire)
    local behavior = sim.define("behavior", "lunatic/tfs:intake", { prototype = content.id })
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, use)
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, intake.on_act)
    behavior:handle("structure.changed", { kind = "react" }, function(ev: StructureChangedPayload)
        intake.sync_switch(ev)
        monitor.refresh(ev.structure)
    end)
    monitor.register()
end

return content
