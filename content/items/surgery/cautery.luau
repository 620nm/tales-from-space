local physical_profiles = require("@lib/physical_profiles")
local surgery = require("@lib/medical/surgery")
-- Seals a wound with heat (tg surgery_tools.dm:65-83).
return {
    id = "cautery",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.cautery.name",
    name = "cautery",
    sprite = "cautery",
    stowed_sprite = "belt_cautery",
    tool = "cautery",
    actions = surgery.tool_actions("cautery"),
}
