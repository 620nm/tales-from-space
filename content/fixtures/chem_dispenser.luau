-- The chem dispenser's one verb: a held vessel goes into its dock (lib/dock.luau).
local dock = require("@lib/dock")

local content = { id = "chem_dispenser" }

if sim ~= nil then
    dock.attach(sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id }))
end

return content
