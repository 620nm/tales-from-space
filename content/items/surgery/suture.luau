local physical_profiles = require("@lib/physical_profiles")
local surgery = require("@lib/medical/surgery")
-- Stitches an incision shut (tg stacks/medical.dm:582).
return {
    id = "suture",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.suture.name",
    name = "suture",
    sprite = "suture",
    stowed_sprite = "belt_suture",
    tool = "suture",
    actions = surgery.tool_actions("suture"),
}
