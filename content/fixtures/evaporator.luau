-- The evaporator's clicks and its working pass (lib/process/evaporator.luau):
-- a held vessel docks, an empty hand opens its panel.
local dock_panel = require("@lib/dock_panel")
local evaporator = require("@lib/process/evaporator")

local content = { id = "evaporator" }

if sim ~= nil then
    for _, key in evaporator.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    sim.define("entity_field", evaporator.BAY_FIELD, { schema = "int", replicate = "server" })
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    dock_panel.attach(behavior, evaporator.PANEL)
    behavior:handle("entity.initialize.done", { kind = "react" }, evaporator.on_initialize)
    behavior:handle("structure.changed", { kind = "react" }, evaporator.on_changed)
    behavior:handle(
        "entity.transfer.done",
        { kind = "react", issued_by_me = true },
        evaporator.on_transfer
    )
    behavior:handle("examine.lines", { kind = "transform" }, evaporator.examine_lines)
end

return content
