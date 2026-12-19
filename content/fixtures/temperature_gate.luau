-- The temperature gate's multitool click reverses its temperature comparator,
-- and any other non-wrench click opens its pack-owned flow panel.
local pipe_alternate = require("@lib/pipe_alternate")
local pipe_panel = require("@lib/pipe_panel")

local content = {
    id = "temperature_gate",
}

if sim ~= nil then
    local def = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    local panel: pipe_panel.PipePanelSpec = {
        machine = "temperature_gate",
        live = { "on", "target_k", "inverted", "in_kpa", "out_kpa", "in_k", "out_k", "powered", "controller" },
        actions = { on = 0, target_k = 16, inverted = 0 },
        decline_protos = { "wrench", "multitool", "rpd" },
    }
    pipe_alternate.attach(def, {
        property = "inverted",
        on_message = "lunatic/tfs:structures.temperature_gate.sensor_reversed",
        off_message = "lunatic/tfs:structures.temperature_gate.sensor_normal",
        fallback_name = "temperature gate",
    }, pipe_panel.opener(panel))
    pipe_panel.handle_acts(def, panel)
end

return content
