local telemetry = require("@lib/station_ai/telemetry")

local content = {
    id = "station_ai_uplink",
}

if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("link.service.reply", { kind = "react" }, telemetry.on_reply)
    sim.handle("link.service.send.done", { kind = "react" }, telemetry.on_send_done)
    sim.handle("round.bootstrap", { kind = "react" }, telemetry.reset)
end

return content
