local vessel_panel = require("@lib/vessel_panel")
local reflection_chamber = require("@lib/process/reflection_chamber")

local content = { id = "reflection_chamber" }

if sim ~= nil then
    for _, key in ipairs(reflection_chamber.message_keys()) do
        sim.define("message", key, { placeholders = {} })
    end
    sim.define("entity_field", reflection_chamber.WATCH_VAR, {
        schema = "bool",
        replicate = "server",
    })
    sim.define("entity_field", reflection_chamber.ENABLED_VAR, {
        schema = "bool",
        replicate = "sight",
    })
    local behavior =
        sim.define("behavior", "lunatic/tfs:reflection_chamber", { prototype = "reflection_chamber" })
    vessel_panel.attach_tank(behavior, {
        decline_protos = { "screwdriver", "crowbar", "analyzer" },
        decline_vessels = false,
        actions = {
            {
                key = "toggle_power",
                label = "lunatic/tfs:action.reflection_chamber.toggle_power",
            },
        },
    })
    behavior:handle(
        "entity.initialize.done",
        { kind = "react" },
        reflection_chamber.on_initialize
    )
    behavior:handle("structure.changed", { kind = "react" }, reflection_chamber.on_changed)
    behavior:handle("examine.lines", { kind = "transform" }, reflection_chamber.examine_lines)
    behavior:handle(
        "interaction.act",
        { kind = "replace", route = "act" },
        reflection_chamber.toggle_power
    )
end

return content
