-- The chem dispenser's clicks: a held vessel docks, an empty hand opens its panel.
local dock = require("@lib/dock")
local native_panel = require("@lib/native_panel")

local content = { id = "chem_dispenser" }

if sim ~= nil then
    dock.attach(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id }),
        native_panel.opener({
            live = { "parts" },
            decline_protos = { "screwdriver", "crowbar", "part_replacer" },
        })
    )
end

return content
