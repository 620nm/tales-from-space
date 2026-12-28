local physical_profiles = require("@lib/physical_profiles")
local surgery = require("@lib/medical/surgery")
-- The first thing a surgeon reaches for (tg surgery_tools.dm:208-231).
return {
    id = "scalpel",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.scalpel.name",
    name = "scalpel",
    sprite = "scalpel",
    stowed_sprite = "belt_scalpel",
    tool = "scalpel",
    actions = surgery.tool_actions("scalpel"),
}
