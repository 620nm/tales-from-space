-- The temperature control unit's panel: bare hand opens the pack-owned
-- pipe window with live thermal properties and fitted parts (lib/pipe_panel.luau).
local pipe_panel = require("@lib/pipe_panel")

local content = { id = "thermomachine" }

if sim ~= nil then
    local def = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    pipe_panel.handle(def, {
        machine = "thermomachine",
        live = { "on", "target_k", "in_k", "in_kpa", "powered", "parts", "controller" },
        actions = { on = 0, target_k = 16 },
        decline_protos = { "crowbar", "part_replacer" },
    })
end

return content
