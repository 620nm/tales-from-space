-- The temperature control unit's panel click: bare hand opens the thermal
-- window with live `parts` readings (lib/native_panel.luau).
local native_panel = require("@lib/native_panel")

local content = { id = "thermomachine" }

if sim ~= nil then
    native_panel.attach(
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id }),
        { live = { "parts" }, decline_protos = { "crowbar", "part_replacer" } }
    )
end

return content
