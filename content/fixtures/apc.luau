local area_power_panel = require("@lib/power/area_power_panel")

-- The area power control (lib/power/area_power_panel.luau). It declares the
-- fields both area power boxes write; `fixtures/power/apn.luau` is the other.
local content = { id = "apc" }

if sim ~= nil then
    area_power_panel.register()
    local definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    area_power_panel.attach(definition, { network = false })
end

return content
