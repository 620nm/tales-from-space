-- Behavior bindings for the research core (`lib/research/core.luau`):
-- attaches the station unlock tree, keeps power/panel appearance synced,
-- advertises the research service on the device network, and clears state on
-- round bootstrap or core despawn.
local core = require("@lib/research/core")

local content = { id = "research_core" }

if sim ~= nil then
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, core.on_initialize)
    behavior:handle("entity.despawn.done", { kind = "react" }, core.on_despawn)
    behavior:handle("structure.changed", { kind = "react" }, core.on_changed)
    behavior:handle("flow.source.done", { kind = "react" }, core.on_flow_source)
    behavior:handle("link.service.delivery", { kind = "react" }, core.on_delivery)
    sim.handle("link.directory.changed", { kind = "react" }, core.on_directory_changed)
    sim.handle("round.bootstrap", { kind = "react" }, core.reset)
end

return content
