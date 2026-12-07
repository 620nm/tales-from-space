-- Stationary tank inspector panel: read-only contents and pressure rating.
local vessel_panel = require("@lib/vessel_panel")

local content = { id = "stationary_tank" }

if sim ~= nil then
    local definition = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    vessel_panel.attach_tank(definition, { decline_protos = { "welder" } })
end

return content
