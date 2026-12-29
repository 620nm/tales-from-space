-- Behavior bindings for the Research Server Rack (lib/research/server_rack.luau).
local server_rack = require("@lib/research/server_rack")

local content = { id = "research_server_rack" }

if sim ~= nil then
    for _, key in server_rack.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    sim.define("message", "lunatic/tfs:research.rack.examine_bays", {
        placeholders = { "occupied", "total" },
    })
    sim.define("message", "lunatic/tfs:research.rack.examine_power", {
        placeholders = { "delivered_w", "demand_w" },
    })
    sim.define("entity_field", server_rack.WATCH_FIELD, {
        schema = "bool",
        replicate = "server",
    })
    sim.define("entity_field", server_rack.SINK_FIELD, {
        schema = "str",
        replicate = "server",
    })
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle(
        "entity.initialize.done",
        { kind = "react" },
        server_rack.on_initialize
    )
    behavior:handle(
        "entity.transfer.done",
        { kind = "react" },
        server_rack.on_transfer
    )
    behavior:handle(
        "flow.source.done",
        { kind = "react" },
        server_rack.on_flow_source
    )
    behavior:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        server_rack.on_use
    )
    behavior:handle(
        "interaction.act",
        { kind = "replace", route = "act" },
        server_rack.on_act
    )
    behavior:handle("examine.lines", { kind = "transform" }, server_rack.examine_lines)
end

return content
