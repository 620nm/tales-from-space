local physical_profiles = require("@lib/physical_profiles")
local radio = require("@lib/radio")

local content = {
    id = "radio_pack",
    category = "devices/comms",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.radio_pack.name",
    name = "Common radio pack",
    sprite = "headset",
    inhand_sprite = { "held_headset_l", "held_headset_r" },
    slot = "back",
    radio = radio.channels.common,
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    script_definition:handle("speech.radio", { kind = "transform", route = "item" }, function(ev)
        return radio.deliver(ev)
    end)
end

return content
