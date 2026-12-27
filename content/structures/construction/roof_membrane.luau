-- Roofing: a ceiling's upper side (docs/turfs/roofing.md). It bears a walker
-- and conduits; a station base goes over it before anything is fastened.
return {
    id = "roof_membrane",
    entity_class = "installed",
    visual_layer = "support",
    name_label = "lunatic/tfs:entity.roof_membrane.name",
    name = "roofing",
    sprite = "roof_membrane_0_0",
    turf = "component:roof_membrane",
    transitions = {
        -- ground.luau's step and time: a deck laid on something solid.
        {
            sound = "smash",
            with = { floor_tile = 1 },
            secs = 1.5,
            into = "add_component:station_base",
            start = "You start laying plating.",
            done = "The plating settles into place.",
        },
    },
}
