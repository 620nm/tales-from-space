-- Pack-owned panel behaviors for in-line flow and trinary pipe machines
-- (content/lib/pipe_panel.luau).
local pipe_panel = require("@lib/pipe_panel")

local content = { id = "pipe_machines" }

if sim ~= nil then
    local specs: { pipe_panel.PipePanelSpec } = {
        {
            machine = "pump",
            live = { "on", "target_kpa", "in_kpa", "out_kpa", "powered", "controller" },
            actions = { on = 0, target_kpa = 16 },
            decline_protos = { "wrench" },
        },
        {
            machine = "volume_pump",
            live = { "on", "rate_lps", "overclocked", "in_kpa", "out_kpa", "powered", "controller" },
            actions = { on = 0, rate_lps = 16 },
            decline_protos = { "wrench", "multitool" },
        },
        {
            machine = "passive_gate",
            live = { "on", "target_kpa", "in_kpa", "out_kpa", "controller" },
            actions = { on = 0, target_kpa = 16 },
            decline_protos = { "wrench" },
        },
        {
            machine = "pressure_valve",
            live = { "on", "target_kpa", "in_kpa", "out_kpa", "controller" },
            actions = { on = 0, target_kpa = 16 },
            decline_protos = { "wrench" },
        },
        {
            machine = "temperature_gate",
            live = { "on", "target_k", "inverted", "in_kpa", "out_kpa", "in_k", "out_k", "powered", "controller" },
            actions = { on = 0, target_k = 16, inverted = 0 },
            decline_protos = { "wrench", "multitool" },
        },
        {
            machine = "temperature_pump",
            live = { "on", "ratio", "in_kpa", "out_kpa", "in_k", "out_k", "powered", "controller" },
            actions = { on = 0, ratio = 16 },
            decline_protos = { "wrench" },
        },
        {
            machine = "air_injector",
            live = { "on", "rate_lps", "line_kpa", "tile_kpa", "powered", "controller" },
            actions = { on = 0, rate_lps = 16 },
            decline_protos = { "wrench" },
        },
        {
            machine = "digital_valve",
            live = { "on", "in_kpa", "out_kpa", "controller" },
            actions = { on = 0 },
            decline_protos = { "wrench" },
        },
        {
            machine = "filter",
            live = { "on", "filter", "rate_lps", "in_kpa", "side_kpa", "out_kpa", "line_limit_kpa", "powered", "controller" },
            actions = { on = 0, filter = 32, rate_lps = 16 },
            decline_protos = { "wrench" },
        },
        {
            machine = "mixer",
            live = { "on", "target_kpa", "ratio", "in_kpa", "side_kpa", "out_kpa", "line_limit_kpa", "powered", "controller" },
            actions = { on = 0, target_kpa = 16, ratio = 16 },
            decline_protos = { "wrench" },
        },
    }

    for _, spec in ipairs(specs) do
        local def = sim.define("behavior", "lunatic/tfs:" .. spec.machine, { prototype = spec.machine })
        pipe_panel.handle(def, spec)
    end
end

return content
