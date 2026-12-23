-- The intake's handlers (lib/process/intake.luau), one set for every depth.
local intake = require("@lib/process/intake")

local content = { id = "intake" }

if sim ~= nil then
    sim.define("entity_field", intake.GOING_DOWN, { schema = "bool", replicate = "server" })
    local travel_timer = sim.define("timer", intake.TRAVEL_TIMER, { scope = "entity" })
    travel_timer:handle("timer.fire", { kind = "react" }, intake.on_timer_fire)
    for _, id in intake.IDS do
        local behavior = sim.define("behavior", "lunatic/tfs:" .. id, { prototype = id })
        behavior:handle("entity.initialize.done", { kind = "react" }, intake.on_initialize)
        behavior:handle("interaction.use", { kind = "replace", route = "interact" }, intake.on_use)
    end
end

return content
