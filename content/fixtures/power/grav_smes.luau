local grav_quench = require("@lib/power/grav_quench")
local grav_smes = require("@lib/power/grav_smes")
local grav_smes_run = require("@lib/power/grav_smes_run")
local power_panel = require("@lib/power/power_panel")

-- The finished machine: its messages, entity telemetry fields, operating and
-- cryogenic cycle (lib/power/grav_smes_run.luau), quench sequence
-- (lib/power/grav_quench.luau), and power panel (lib/power/power_panel.luau).
-- Every build step past the weld is a native transition in
-- structures/power/grav_smes.luau.
local content = { id = "grav_smes" }
if sim ~= nil then
    for _, key in grav_smes.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    for _, spec in grav_smes_run.message_specs() do
        sim.define("message", spec.key, { placeholders = spec.placeholders })
    end
    for _, spec in grav_quench.message_specs() do
        sim.define("message", spec.key, { placeholders = spec.placeholders })
    end
    grav_smes_run.define_fields()
    grav_quench.define()
    local ramp_timer = sim.define("timer", grav_smes_run.RAMP_TIMER, { scope = "entity" })
    ramp_timer:handle("timer.fire", { kind = "react" }, grav_smes_run.on_timer_fire)
    local quench_warning_timer =
        sim.define("timer", grav_quench.TIMERS.WARNING, { scope = "entity" })
    quench_warning_timer:handle("timer.fire", { kind = "react" }, grav_quench.on_warning_timer)
    local quench_rupture_timer =
        sim.define("timer", grav_quench.TIMERS.RUPTURE, { scope = "entity" })
    quench_rupture_timer:handle("timer.fire", { kind = "react" }, grav_quench.on_rupture_timer)
    local quench_detonate_timer =
        sim.define("timer", grav_quench.TIMERS.DETONATE, { scope = "entity" })
    quench_detonate_timer:handle("timer.fire", { kind = "react" }, grav_quench.on_detonate_timer)
    local quench_arc_timer = sim.define("timer", grav_quench.TIMERS.ARC, { scope = "entity" })
    quench_arc_timer:handle("timer.fire", { kind = "react" }, grav_quench.on_arc_timer)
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
    definition:handle("flow.store_excess.done", { kind = "react" }, function(ev: FlowStoreExcessDonePayload)
        grav_smes_run.on_store_excess(ev)
        grav_quench.on_store_excess(ev)
    end)
    sim.handle("force.radial.done", { kind = "react" }, grav_quench.on_radial_done)
    sim.handle("round.bootstrap", { kind = "react" }, grav_quench.reset)
    sim.handle(grav_quench.EVENTS.WARNING, { kind = "react" }, grav_quench.on_event_warning)
    sim.handle(grav_quench.EVENTS.BEGIN, { kind = "react" }, grav_quench.on_event_begin)
    sim.handle(grav_quench.EVENTS.DONE, { kind = "react" }, grav_quench.on_event_done)
end
return content
