local controller = require("@lib/controller")
local pipe_panel = require("@lib/pipe_panel")

local content = { id = "bidirectional_vent" }
if sim ~= nil then
    local def = sim.define("behavior", "lunatic/tfs:bidirectional_vent", { prototype = content.id })
    def:handle("link.message.done", { kind = "react" }, controller.device)
    def:handle("atmos.pressure_target.done", { kind = "react" }, controller.pressure)
    pipe_panel.handle(def, {
        machine = "bidirectional_vent",
        live = {
            "on",
            "target_kpa",
            "release_below_kpa",
            "siphon_above_kpa",
            "line_kpa",
            "out_kpa",
            "line_limit_kpa",
            "tile_kpa",
            "powered",
            "controller",
        },
        actions = { on = 0, target_kpa = 16, release_below_kpa = 16, siphon_above_kpa = 16 },
        decline_protos = { "wrench" },
    })
end
return content
