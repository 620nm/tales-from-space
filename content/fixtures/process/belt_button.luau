-- Roster wiring for the belt button (lib/process/belt_controls.luau).
local belt_controls = require("@lib/process/belt_controls")

local content = { id = "belt_button" }

if sim ~= nil then
    belt_controls.attach(sim.define("behavior", "lunatic/tfs:belt_button", { prototype = content.id }), false)
end

return content
