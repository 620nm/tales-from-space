local area_power_panel = require("@lib/power/area_power_panel")
local telemetry = require("@lib/station_ai/telemetry")

-- The area power and network box: the area power control's panel, ladder and
-- alarm with the room's network beside them (lib/power/area_power_panel.luau).
-- Parity with `access_point.luau`: handles addressed AI service replies
-- (`turbine.control`, `research.rack`) through `station_ai/telemetry.luau`.
local content = { id = "apn" }

if sim ~= nil then
    local definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    area_power_panel.attach(definition, { network = true })
    definition:handle("link.service.reply", { kind = "react" }, telemetry.on_reply)
end

return content
