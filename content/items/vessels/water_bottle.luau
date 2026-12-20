local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local vessel = require("@lib/vessel")

local content = {
    id = "water_bottle",
    category = "food/drinks",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.water_bottle.name",
    name = "bottle of water",
    sprite = "water_bottle_small",
    volume_ml = 50,
    -- What a machine's dock takes (lib/dock.luau).
    hint_tags = { "vessel" },
    sealed = true,
    resealable = true,
    acts_on_items = true,
    contents = { water = 1.2375, fluorine = 0.0125 },
    fill_sprites = {
        { 10, "water_bottle_small_fill_10" },
        { 25, "water_bottle_small_fill_25" },
        { 50, "water_bottle_small_fill_50" },
        { 75, "water_bottle_small_fill_75" },
        { 80, "water_bottle_small_fill_80" },
        { 90, "water_bottle_small_fill_90" },
    },
    variants = {
        empty = {
            name_label = "lunatic/tfs:entity.water_bottle.empty.name",
            name = "empty water bottle",
            contents = {},
            sealed = false,
        },
    },
}
local vessel_spec: vessel.Spec = {
    id = content.id,
    noun = "bottle",
    phases = { "liquid" },
    pour = { units = 10 },
    spill = true,
}
content.actions = vessel.actions(vessel_spec)
content.actions[#content.actions + 1] = action_rules.self_use("toggle_seal")

if sim ~= nil then
    local d = vessel.attach(vessel_spec)
    d:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        if assert(sim.matter_read(ev.subject)).sealed then
            sim.vessel.unseal({ entity = ev.subject })
        else
            sim.vessel.seal({ entity = ev.subject })
        end
        return true
    end)
end
return content
