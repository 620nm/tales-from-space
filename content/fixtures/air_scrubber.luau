local scrubber_panel = require("@lib/scrubber_panel")

-- The air scrubber's window (lib/scrubber_panel.luau), and nothing else. Like
-- the vent (fixtures/vent.luau) it says nothing about the air it stands in.
local content = {
    id = "air_scrubber",
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    scrubber_panel.handle(script_definition, false)
end

return content
