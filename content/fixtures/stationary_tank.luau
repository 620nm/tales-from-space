-- Stationary tank inspector panel: read-only contents and pressure rating.
local phase_flush = require("@lib/matter/phase_flush")
local vessel_panel = require("@lib/vessel_panel")

local content = { id = "stationary_tank" }

if sim ~= nil then
    local definition = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    phase_flush.attach_container(definition, nil, vessel_panel.tank_opener())
end

return content
