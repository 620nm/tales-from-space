local physical_profiles = require("@lib/physical_profiles")
local vessel = require("@lib/vessel")

local content = {
    id = "beaker_cryostasis",
    category = "chemistry/vessels",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.beaker_cryostasis.name",
    name = "cryostasis beaker",
    sprite = "beaker_cryostasis",
    volume_ml = 50,
    -- What a machine's dock takes (lib/dock.luau).
    hint_tags = { "vessel" },
    reactive = false,
    acts_on_items = true,
}
local vessel_spec: vessel.Spec = {
    id = content.id,
    noun = "beaker",
    phases = { "liquid", "solid" },
    pour = { units = 10 },
    sip = { units = 2 },
    spill = true,
}
content.actions = vessel.actions(vessel_spec)

if sim ~= nil then
    vessel.attach(vessel_spec)
end
return content
