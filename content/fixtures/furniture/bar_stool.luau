-- Roster wiring for `bar_stool` (lib/seats.luau).
local seats = require("@lib/seats")

local content = { id = "bar_stool" }
if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:bar_stool", { prototype = content.id })
    seats.attach_plain(behavior)
end
return content
