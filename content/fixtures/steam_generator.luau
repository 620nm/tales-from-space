-- The steam generator's clicks: a held vessel docks, an empty hand opens its panel.
local dock_panel = require("@lib/dock_panel")

local content = { id = "steam_generator" }

if sim ~= nil then
    dock_panel.attach(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id }),
        {
            mode = "line_dock",
            parts = true,
            decline_protos = { "crowbar", "part_replacer" },
        }
    )
end

return content
