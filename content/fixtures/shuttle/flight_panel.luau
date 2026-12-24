local controls = require("@lib/shuttles/controls")
local content = { id = "flight_panel" }

if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:flight_panel", { prototype = content.id })
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, controls.use)
    behavior:handle("examine.lines", { kind = "transform" }, controls.examine)
end

return content
