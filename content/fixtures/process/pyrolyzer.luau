-- The pyrolyzer's handlers (lib/process/pyrolyzer.luau).
local pyrolyzer = require("@lib/process/pyrolyzer")

local content = { id = pyrolyzer.PROTOTYPE }

if sim ~= nil then
    for _, key in pyrolyzer.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    sim.define("entity_field", pyrolyzer.WATCH_FIELD, { schema = "bool", replicate = "server" })
    sim.define("entity_field", pyrolyzer.BAY_FIELD, { schema = "bool", replicate = "server" })
    sim.define("entity_field", pyrolyzer.FEED_FIELD, { schema = "str", replicate = "server" })
    sim.define("entity_field", pyrolyzer.TARGET_FIELD, { schema = "float", replicate = "server" })
    sim.define("entity_field", pyrolyzer.STATUS_FIELD, { schema = "str", replicate = "server" })
    local behavior = sim.define("behavior", "lunatic/tfs:pyrolyzer", { prototype = content.id })
    behavior:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload): boolean | { replaced: boolean }
            return pyrolyzer.on_use(ev) or { replaced = false }
        end
    )
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, pyrolyzer.on_act)
    behavior:handle(
        "entity.transfer.done",
        { kind = "react", issued_by_me = true },
        pyrolyzer.on_transfer
    )
    behavior:handle("matter.transfer.done", { kind = "react", issued_by_me = true }, pyrolyzer.on_draw)
    behavior:handle("entity.initialize.done", { kind = "react" }, pyrolyzer.on_initialize)
    behavior:handle("structure.changed", { kind = "react" }, pyrolyzer.on_changed)
    behavior:handle("examine.lines", { kind = "transform" }, pyrolyzer.examine_lines)
end

return content
