local action_rules = require("@lib/action_rules")
local physical_profiles = require("@lib/physical_profiles")

local content = {
    id = "hover_harness",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.hover_harness.name",
    name = "hover harness",
    sprite = "eva_suit",
}

content.actions = { action_rules.self_use("toggle_hover") }

if sim ~= nil then
    local enabled = "lunatic/tfs:hover_harness_enabled"
    sim.define("script_var", enabled, { replicate = "server", private = true })
    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        local hovering = sim.var(ev.actor, enabled) ~= true
        sim.set_body_facts(ev.actor, {
            aloft = hovering,
            crossing = if hovering then "fly" else "walk",
        })
        sim.script_var.set({ scope = ev.actor, key = enabled, value = hovering })
        return true
    end)
end

return content
