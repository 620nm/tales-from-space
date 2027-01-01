local controls = require("@lib/shuttles/controls")
local helm = require("@lib/shuttles/helm")
local set_down = require("@lib/shuttles/set_down")
local content = { id = helm.PROTOTYPE }

if sim ~= nil then
    for _, name in helm.LABELS do
        sim.define("message", helm.MESSAGES .. name, { placeholders = {} })
    end
    local areas = {
        kind = "optional",
        inner = {
            kind = "list",
            item = { kind = "record", fields = { x = "int", y = "int", width = "int", height = "int" } },
            max_len = 64,
        },
    }
    sim.define("entity_field", helm.FIELD, {
        schema = {
            kind = "record",
            fields = {
                pilot = "entity?",
                want_x = "int",
                want_y = "int",
                want_height = "int",
                x = "float",
                y = "float",
                height = "float",
                from_x = "float?",
                from_y = "float?",
                drive_seconds = "float",
                ease_tick = "int?",
                setting_down = "bool?",
                climb_to = "float?",
                reason = "str?",
                site = "str?",
                site_side = "str?",
                level = "float?",
                landing_seconds = "int?",
                waits = "bool?",
                deck = areas,
                blocked = areas,
                ground_level = "int?",
                pad = { kind = "optional", inner = { kind = "record", fields = { x = "int", y = "int", z = "int", turns = "int" } } },
                beat = "bool?",
                idle_seconds = "float",
            },
        },
        replicate = "server",
    })
    local timer = sim.define("timer", helm.TIMER, { scope = "entity" })
    timer:handle("timer.fire", { kind = "react" }, helm.fire)
    timer:handle("camera.move.done", { kind = "react", issued_by_me = true }, helm.looked)
    sim.handle("chart.drive.ended", { kind = "react" }, helm.drive_ended)
    local behavior = sim.define("behavior", "lunatic/tfs:flight_panel", { prototype = content.id })
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, controls.use)
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, set_down.act)
    behavior:handle("control.direction", { kind = "react", route = "lifecycle" }, helm.direction)
    behavior:handle("examine.lines", { kind = "transform" }, controls.examine)
end

return content
