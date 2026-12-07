local scrubber_panel = require("@lib/scrubber_panel")

-- The sump pump's window: the scrubber's (lib/scrubber_panel.luau), over
-- liquids.
local content = {
    id = "sump_pump",
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    scrubber_panel.handle(script_definition, true)
end

return content
