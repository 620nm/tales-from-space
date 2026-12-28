-- Roster wiring for `stool` (lib/seats.luau).
local seats = require("@lib/seats")

local content = { id = "stool" }
if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:stool", { prototype = content.id })
    seats.attach_plain(behavior)
end
return content
