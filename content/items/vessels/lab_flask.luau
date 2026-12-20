local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local vessel = require("@lib/vessel")

-- A two-liter pressure flask for gas synthesis. It keeps the bottle's
-- handling and fill art while giving the chemistry lab a shell large enough
-- for a useful syngas batch.
local content = {
    id = "lab_flask",
    category = "chemistry/vessels",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.lab_flask.name",
    name = "lab pressure flask",
    sprite = "bottle",
    volume_ml = 2000,
    -- What a machine's dock takes (lib/dock.luau).
    hint_tags = { "vessel" },
    sealed = true,
    resealable = true,
    interaction_labels = {
        self = { label = "lunatic/tfs:ui.affordance.toggle_flask_valve" },
    },
    acts_on_items = true,
    fill_sprites = {
        { 1, "bottle_fill_1" },
        { 20, "bottle_fill_20" },
        { 40, "bottle_fill_40" },
        { 60, "bottle_fill_60" },
        { 80, "bottle_fill_80" },
        { 100, "bottle_fill_100" },
    },
    -- A 2 L pressure vessel rated above the 6 MPa lab charge. The canister
    -- source is rated to 500 MPa; this flask gives a realistic lower limit
    -- while leaving the commissioned 6 MPa batch safely below it.
    failure = {
        integrity = 200,
        break_at = 0.5,
        limit_kpa = 10000,
        damage_min = 5,
        damage_max = 50,
        on_break = "leak",
        -- tg's leaking tank: a quarter of what it holds per pass
        -- (`air_contents.remove_ratio(0.25)`, tanks.dm:344).
        leak_fraction = 0.25,
        sound = "spray",
        message = "lunatic/tfs:lib.vessel.tank_leak",
    },
}

local vessel_spec: vessel.Spec = {
    id = content.id,
    noun = "lab flask",
    phases = { "liquid", "solid" },
    open_to_pour = true,
    pour = { units = 10 },
}
content.actions = vessel.actions(vessel_spec)
content.actions[#content.actions + 1] = action_rules.self_use("toggle_flask_valve")

if sim ~= nil then
    local definition = vessel.attach(vessel_spec)
    definition:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        if assert(sim.matter_read(ev.subject)).sealed then
            sim.vessel.unseal({ entity = ev.subject })
        else
            sim.vessel.seal({ entity = ev.subject })
        end
        return true
    end)
end

return content
