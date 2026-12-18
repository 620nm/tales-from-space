local phase_flush = require("@lib/matter/phase_flush")
local pipe_alternate = require("@lib/pipe_alternate")
local vessel_panel = require("@lib/vessel_panel")
local reflection_chamber = require("@lib/process/reflection_chamber")

local content = { id = "reflection_chamber" }

if sim ~= nil then
    for _, key in reflection_chamber.message_keys() do
        sim.define("message", key, { placeholders = {} })
    end
    sim.define("message", "lunatic/tfs:structures.reflection_chamber.flow_reversed", {
        placeholders = { "machine" },
    })
    sim.define("message", "lunatic/tfs:structures.reflection_chamber.flow_normal", {
        placeholders = { "machine" },
    })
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
    local intact_panel = vessel_panel.tank_opener({
        actions = {
            {
                key = "toggle_power",
                label = "lunatic/tfs:action.reflection_chamber.toggle_power",
            },
            {
                key = "reverse_flow",
                label = "lunatic/tfs:action.reflection_chamber.reverse_flow",
            },
        },
        dial_actions = { "stop_kpa", "target_kpa" },
        extra_live = { "inverted", "stop_kpa", "target_kpa", "in_kpa", "in_k", "out_kpa", "out_k" },
    })
    local broken_panel = vessel_panel.tank_opener()
    pipe_alternate.attach(behavior, {
        property = "inverted",
        on_message = "lunatic/tfs:structures.reflection_chamber.flow_reversed",
        off_message = "lunatic/tfs:structures.reflection_chamber.flow_normal",
        fallback_name = "reflection chamber",
        guard = reflection_chamber.is_intact,
    }, function(ev: InteractionUsePayload): boolean
        if phase_flush.try_container(ev, reflection_chamber.FLUSH_POLICY) then
            return true
        end
        if reflection_chamber.is_intact(ev.subject) then
            return intact_panel(ev)
        end
        return broken_panel(ev)
    end)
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
        reflection_chamber.on_act
    )
end

return content
