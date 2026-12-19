-- The brass liquid pump's multitool click defeats or re-engages its pressure
-- limiters, and any other non-wrench click opens its pack-owned flow panel.
local pipe_alternate = require("@lib/pipe_alternate")
local pipe_panel = require("@lib/pipe_panel")

local content = {
    id = "liquid_pump",
}

if sim ~= nil then
    local def = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    local panel: pipe_panel.PipePanelSpec = {
        machine = "liquid_pump",
        live = { "on", "rate_lps", "overclocked", "in_kpa", "out_kpa", "powered", "blocked", "controller" },
        actions = { on = 0, rate_lps = 16 },
        decline_protos = { "wrench", "multitool", "rpd" },
    }
    pipe_alternate.attach(def, {
        property = "overclocked",
        on_message = "lunatic/tfs:structures.liquid_pump.limiters_off",
        off_message = "lunatic/tfs:structures.liquid_pump.limiters_on",
        fallback_name = "liquid pump",
    }, pipe_panel.opener(panel))
    pipe_panel.handle_acts(def, panel)
end

return content
