-- Behavior bindings for the research protolathe (`lib/research/protolathe.luau`):
-- opens the scripted `protolathe` fabrication window on empty-hand click,
-- syncs unlocked grant words from the linked research core over `research.core`,
-- runs the free stock-part print queue, and tracks power and panel changes.
local terminal = require("@lib/vault/terminal")
local protolathe = require("@lib/research/protolathe")

local content = { id = "protolathe" }

if sim ~= nil then
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    protolathe.install(behavior)
    terminal.install(behavior, content.id)
end

return content
