local grav_smes = require("@lib/power/grav_smes")
local grav_smes_run = require("@lib/power/grav_smes_run")
local power_panel = require("@lib/power/power_panel")

-- The finished machine: its messages, entity telemetry fields, operating and
-- cryogenic cycle (lib/power/grav_smes_run.luau), and power panel
-- (lib/power/power_panel.luau). Every build step past the weld is a native
-- transition in structures/power/grav_smes.luau.
local content = { id = "grav_smes" }
if sim ~= nil then
    for _, key in grav_smes.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    for _, spec in grav_smes_run.message_specs() do
        sim.define("message", spec.key, { placeholders = spec.placeholders })
    end
    grav_smes_run.define_fields()
    local ramp_timer = sim.define("timer", grav_smes_run.RAMP_TIMER, { scope = "entity" })
    ramp_timer:handle("timer.fire", { kind = "react" }, grav_smes_run.on_timer_fire)
    local definition = sim.define("behavior", "lunatic/tfs:grav_smes", { prototype = content.id })
    power_panel.handle(definition, grav_smes_run.panel_config())
    definition:handle("entity.initialize.done", { kind = "react" }, grav_smes_run.on_initialize)
    definition:handle("structure.changed", { kind = "react" }, grav_smes_run.on_changed)
    definition:handle("flow.store.done", { kind = "react" }, grav_smes_run.on_store)
    definition:handle("flow.load.done", { kind = "react" }, grav_smes_run.on_load)
    definition:handle(
        "vessel.temperature_watch.done",
        { kind = "react" },
        grav_smes_run.on_temperature_watch
    )
    definition:handle(
        "structural.threshold.done",
        { kind = "react" },
        grav_smes_run.on_structural_threshold
    )
    definition:handle("flow.store_excess.done", { kind = "react" }, grav_smes_run.on_store_excess)
end
return content
