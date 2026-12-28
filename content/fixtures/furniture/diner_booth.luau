-- Roster wiring for `diner_booth` (lib/seats.luau).
local seats = require("@lib/seats")

local content = { id = "diner_booth" }
if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:diner_booth", { prototype = content.id })
    seats.attach_plain(behavior)
    seats.attach_linear_join(behavior, content.id)
end
return content
