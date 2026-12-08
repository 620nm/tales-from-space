-- The evaporator's clicks: a held vessel docks, an empty hand opens its panel.
local dock_panel = require("@lib/dock_panel")

local content = { id = "evaporator" }

if sim ~= nil then
    dock_panel.attach(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id }),
        {
            mode = "line_dock",
            parts = true,
            thermostat = {
                target_k = 373.15,
                coeff = 0.1,
                max_k = 1000,
                has_parts = true,
                pipe_switch = true,
                state_driven = true,
            },
        }
    )
end

return content
