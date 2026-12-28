local physical_profiles = require("@lib/physical_profiles")
local surgery = require("@lib/medical/surgery")
-- Cuts through bone (tg surgery_tools.dm:268-290): force 15, edged.
return {
    id = "circular_saw",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.circular_saw.name",
    name = "circular saw",
    sprite = "circular_saw",
    stowed_sprite = "belt_circular_saw",
    tool = "saw",
    actions = surgery.tool_actions("circular_saw"),
}
