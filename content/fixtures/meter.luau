-- Pipe flow meter inspector panel: connected meters open the live line readout;
-- disconnected meters decline so the engine's blind chat reading answers.
local vessel_panel = require("@lib/vessel_panel")

local content = { id = "meter" }

if sim ~= nil then
    local definition = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    vessel_panel.attach_meter(definition)
end

return content
