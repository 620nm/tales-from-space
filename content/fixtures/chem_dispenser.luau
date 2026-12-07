-- The chem dispenser's clicks: a held vessel docks, an empty hand opens its panel.
local dock_panel = require("@lib/dock_panel")

local content = { id = "chem_dispenser" }

if sim ~= nil then
    dock_panel.attach(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id }),
        {
            mode = "mint",
            parts = true,
            decline_protos = { "screwdriver", "crowbar", "part_replacer" },
        }
    )
end

return content
