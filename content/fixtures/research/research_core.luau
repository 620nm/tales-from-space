-- Behavior bindings for the research core (`lib/research/core.luau` and
-- `lib/research/disk.luau`): attaches the station unlock tree, keeps
-- power/panel appearance synced, advertises the research service on the device
-- network, drives the floppy backup slot and panel, and clears state on round
-- bootstrap or core despawn.
local core = require("@lib/research/core")
local disk = require("@lib/research/disk")

local content = { id = "research_core" }

if sim ~= nil then
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, core.on_initialize)
    behavior:handle("entity.despawn.done", { kind = "react" }, core.on_despawn)
    behavior:handle("structure.changed", { kind = "react" }, core.on_changed)
    behavior:handle("flow.source.done", { kind = "react" }, core.on_flow_source)
    behavior:handle("link.service.delivery", { kind = "react" }, core.on_delivery)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, disk.on_use)
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, disk.on_act)
    sim.handle("documents.write.done", { kind = "react" }, disk.on_write_done)
    sim.handle("entity.transfer.done", { kind = "react" }, disk.on_transfer_done)
    sim.handle("entity.location.changed", { kind = "react" }, disk.on_location_changed)
    sim.handle("link.directory.changed", { kind = "react" }, core.on_directory_changed)
    sim.handle("round.bootstrap", { kind = "react" }, core.reset)
    sim.handle("round.bootstrap", { kind = "react" }, disk.reset)
end

return content
