local physical_profiles = require("@lib/physical_profiles")
local surgery = require("@lib/medical/surgery")
-- Holds an incision open (tg surgery_tools.dm:1-16).
return {
    id = "retractor",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.retractor.name",
    name = "retractor",
    sprite = "retractor",
    stowed_sprite = "belt_retractor",
    tool = "retractor",
    actions = surgery.tool_actions("retractor"),
}
