-- Behavior bindings for the Research Server Rack (lib/research/server_rack.luau).
local server_rack = require("@lib/research/server_rack")
local server_state = require("@lib/research/server_state")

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
    sim.define("entity_field", server_state.FIELD_AI_SHARE, {
        schema = {
            kind = "int",
            min = server_state.MIN_AI_SHARE_PCT,
            max = server_state.MAX_AI_SHARE_PCT,
        },
        default = 0,
        replicate = "server",
    })
    sim.define("entity_field", server_state.FIELD_LAST_CHANGER, {
        schema = { kind = "str", max_bytes = server_state.MAX_CHANGER_BYTES },
        default = "",
        replicate = "server",
    })
    sim.define("entity_field", server_state.FIELD_FRACTION, {
        schema = { kind = "float", min = 0.0 },
        default = 0.0,
        replicate = "server",
    })
    sim.define("entity_field", server_state.FIELD_AI_FRACTION, {
        schema = { kind = "float", min = 0.0 },
        default = 0.0,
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
        "entity.despawn.done",
        { kind = "react" },
        server_rack.on_despawn
    )
    behavior:handle(
        "structure.changed",
        { kind = "react" },
        server_rack.on_changed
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
        "link.service.delivery",
        { kind = "react" },
        server_rack.on_delivery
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
    sim.handle("link.directory.changed", { kind = "react" }, server_rack.on_directory_changed)
    sim.handle("round.bootstrap", { kind = "react" }, server_rack.reset)
end

return content
