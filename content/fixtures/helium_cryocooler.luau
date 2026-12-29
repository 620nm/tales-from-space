-- The helium cryocooler's control panel: opens the pack-owned pipe window
-- with live thermal properties and setpoint controls (lib/pipe_panel.luau).
local pipe_panel = require("@lib/pipe_panel")

local content = { id = "helium_cryocooler" }

if sim ~= nil then
    local def = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    pipe_panel.handle(def, {
        machine = "helium_cryocooler",
        live = { "on", "target_k", "in_k", "in_kpa", "powered", "controller" },
        actions = { on = 0, target_k = 16 },
        decline_protos = {},
    })
end

return content
