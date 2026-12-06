-- The evaporator's one verb: a held vessel goes into its dock (lib/dock.luau).
local dock = require("@lib/dock")

local content = { id = "evaporator" }

if sim ~= nil then
    dock.attach(sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id }))
end

return content
