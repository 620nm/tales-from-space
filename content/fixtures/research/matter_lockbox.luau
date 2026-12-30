local terminal = require("@lib/vault/terminal")

local content = { id = "matter_lockbox" }
if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    terminal.install(behavior, content.id)
end

return content
