-- The electrolyzer's clicks, window and work (lib/process/electrolyzer.luau).
local dock = require("@lib/dock")
local electrolyzer = require("@lib/process/electrolyzer")

local content = { id = "electrolyzer" }

if sim ~= nil then
    for _, key in electrolyzer.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    for _, key in { electrolyzer.REVERSE.on_message, electrolyzer.REVERSE.off_message } do
        sim.define("message", key, { placeholders = { "machine" } })
    end
    for _, key in { electrolyzer.BAY_FIELD, electrolyzer.WATCH_FIELD } do
        sim.define("entity_field", key, { schema = "bool", replicate = "server" })
    end
    sim.define("entity_field", electrolyzer.STATUS_FIELD, {
        schema = { kind = "enum", values = electrolyzer.STATUSES },
        replicate = "server",
    })
    local behavior = sim.define("behavior", "lunatic/tfs:electrolyzer", { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, electrolyzer.on_initialize)
    behavior:handle("structure.changed", { kind = "react" }, electrolyzer.on_changed)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, electrolyzer.on_use)
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, electrolyzer.on_act)
    behavior:handle(
        "entity.transfer.done",
        { kind = "react", issued_by_me = true },
        dock.answer
    )
    behavior:handle("examine.lines", { kind = "transform" }, electrolyzer.examine_lines)
end

return content
