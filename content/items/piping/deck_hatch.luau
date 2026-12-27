local physical_profiles = require("@lib/physical_profiles")
local deck_adapter = require("@lib/atmos/deck_adapter")

-- One exposed-deck fitting carries the station's pipe and power runs downward.
local content = {
    id = "deck_hatch",
    category = "atmos/pipes",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.deck_hatch.name",
    name = "deck hatch",
    hint_tags = { "pipe_part" },
    sprite = "deck_hatch",
    inhand_sprite = { "held_pipe_l", "held_pipe_r" },
}

content.actions = { deck_adapter.install_action("fit_deck_hatch") }

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    deck_adapter.attach(
        script_definition,
        "hatch",
        "lunatic/tfs:items.deck_hatch.you_start_fitting"
    )
end

return content
