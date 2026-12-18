-- Portable gas canister panel: primary click opens the regulator/valve window;
-- wrenching and held vessels decline to their own handlers.
local phase_flush = require("@lib/matter/phase_flush")
local phase_flush_policy = require("@lib/matter/phase_flush_policy")
local vessel_panel = require("@lib/vessel_panel")

local content = { id = "canister" }
local CANISTER_FLUSH_POLICY =
    phase_flush_policy.refuse_broken("lunatic/tfs:structures.canister.broken_flush_refusal")

if sim ~= nil then
    local definition = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    local open_panel = vessel_panel.canister_opener({ liquid = false })
    definition:handle("interaction.act", { kind = "replace", route = "act" }, vessel_panel.canister_act)
    phase_flush.attach_container(definition, CANISTER_FLUSH_POLICY, open_panel)
end

return content
