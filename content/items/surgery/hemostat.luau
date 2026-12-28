local physical_profiles = require("@lib/physical_profiles")
local surgery = require("@lib/medical/surgery")
-- Clamps a bleeder and lifts an organ out (tg surgery_tools.dm:32-49).
return {
    id = "hemostat",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.hemostat.name",
    name = "hemostat",
    sprite = "hemostat",
    stowed_sprite = "belt_hemostat",
    tool = "hemostat",
    actions = surgery.tool_actions("hemostat"),
}
