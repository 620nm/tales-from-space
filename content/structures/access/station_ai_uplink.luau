-- Install the core on a walkable tile. This wired interface has a fixed
-- address and occupies a hub slot on the chosen network router.
return {
    id = "station_ai_uplink",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.station_ai_uplink.name",
    name = "AI uplink",
    sprite = "access_point",
    script = "station_ai_uplink",
    occupancy = {},
    link = {
        role = "hub",
        radius = 1,
        capacity = 0,
        auto_join = "never",
        device_link_interface = true,
    },
}
