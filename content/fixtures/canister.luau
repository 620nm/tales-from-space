-- Portable gas canister panel: primary click opens the regulator/valve window;
-- wrenching and held vessels decline to their own handlers.
local vessel_panel = require("@lib/vessel_panel")

local content = { id = "canister" }

if sim ~= nil then
    local definition = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    vessel_panel.attach_canister(definition, { liquid = false })
end

return content
