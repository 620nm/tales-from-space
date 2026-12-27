local area_power_panel = require("@lib/power/area_power_panel")

-- The mains-only area power control uses the same panel and ladder as APC.
local content = { id = "apc_no_cell" }

if sim ~= nil then
    local definition = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    area_power_panel.attach(definition, { network = false, parts = false })
end

return content
