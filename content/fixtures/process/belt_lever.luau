-- Roster wiring for the belt lever (lib/process/belt_controls.luau).
local belt_controls = require("@lib/process/belt_controls")

local content = { id = "belt_lever" }

if sim ~= nil then
    sim.define("entity_field", belt_controls.ONE_WAY_FIELD, { schema = "bool", replicate = "server" })
    belt_controls.attach(sim.define("behavior", "lunatic/tfs:belt_lever", { prototype = content.id }), true)
end

return content
