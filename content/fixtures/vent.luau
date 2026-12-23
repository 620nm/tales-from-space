local pipe_panel = require("@lib/pipe_panel")

-- The air vent's window (lib/pipe_panel.luau), and nothing else.
--
-- What the fan does is native: which way it blows, the dead band it holds a
-- room to, the pressures it reads and the picture it wears (the engine's
-- docs/atmos/room-devices.md). It says nothing about the air it stands in: an
-- air alarm reads that tile for itself.
local content = {
    id = "vent",
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    pipe_panel.handle(script_definition, {
        machine = "vent",
        live = {
            "on",
            "target_kpa",
            "release_below_kpa",
            "siphon_above_kpa",
            "line_kpa",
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
