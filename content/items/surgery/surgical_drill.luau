local physical_profiles = require("@lib/physical_profiles")
local surgery = require("@lib/medical/surgery")
-- Drills a hole in bone (tg surgery_tools.dm:158-178): force 15, pointy.
return {
    id = "surgical_drill",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.surgical_drill.name",
    name = "surgical drill",
    sprite = "surgical_drill",
    stowed_sprite = "belt_surgical_drill",
    tool = "drill",
    actions = surgery.tool_actions("surgical_drill"),
}
