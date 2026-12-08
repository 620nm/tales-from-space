-- The chem dispenser's clicks: a held vessel docks, an empty hand opens its panel.
local chem_dispenser_shelf = require("@lib/chem_dispenser_shelf")
local dock_panel = require("@lib/dock_panel")

local content = { id = "chem_dispenser" }

if sim ~= nil then
    dock_panel.attach(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id }),
        {
            mode = "mint",
            parts = true,
            mint = {
                dispense_mol = 0.75,
                dispense_min = 0.025,
                dispense_max = 1.25,
                dispense_step = 0.025,
                temperature_k = 300,
                shelf = chem_dispenser_shelf,
            },
        }
    )
end

return content
