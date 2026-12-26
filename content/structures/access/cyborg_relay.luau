-- A short-range network hub paired to one commissioned android shell.

local content = {
    id = "cyborg_relay",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.cyborg_relay.name",
    name = "cyborg relay",
    sprite = "access_point",
    occupancy = {},
    link = {
        role = "hub",
        radius = 1,
        capacity = 0,
        auto_join = "never",
        device_link_interface = true,
    },
}

return content
