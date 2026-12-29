-- Behavior bindings for the research console (`lib/research/console.luau`):
-- opens the scripted `research_console` window on empty-hand click, routes
-- panel actions to the linked core over the device network, and tracks
-- replies, failed sends, power changes, and directory updates.
local console = require("@lib/research/console")

local content = { id = "research_console" }

if sim ~= nil then
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, console.on_initialize)
    behavior:handle("entity.despawn.done", { kind = "react" }, console.on_despawn)
    behavior:handle("structure.changed", { kind = "react" }, console.on_changed)
    behavior:handle("flow.source.done", { kind = "react" }, console.on_flow_source)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, console.on_use)
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, console.on_act)
    behavior:handle("link.service.reply", { kind = "react" }, console.on_reply)
    sim.handle("link.service.send.done", { kind = "react" }, console.on_send_done)
    sim.handle("link.directory.changed", { kind = "react" }, console.on_directory_changed)
    sim.handle("round.bootstrap", { kind = "react" }, console.reset)
end

return content
