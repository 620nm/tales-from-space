local power_panel = require("@lib/power/power_panel")

-- The superconducting power storage unit's panel (lib/power/power_panel.luau).
local content = {
    id = "smes",
}

if sim ~= nil then
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    power_panel.handle(behavior, {
        throttles = true,
    })
end

return content
