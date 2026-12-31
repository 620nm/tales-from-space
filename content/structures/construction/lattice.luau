-- The first half of tg's EVA deck: a fixed, passable lattice raised
-- from one rod, then replaced by a catwalk with one more. Canonical
-- description, picture, smoothing, and refund are lattice.dm:1-19,
-- 69-82; the two rod steps and tile handoff are _open.dm:606-652.
-- Fall, footstep, and turf-trait effects have no pack substrate.
return {
    id = "lattice",
    entity_class = "installed",
    visual_layer = "support",
    name_label = "lunatic/tfs:entity.lattice.name",
    name = "lattice",
    sprite = "lattice-0",
    occupancy = {},
    turf = "component:lattice",
    examine = {
        flavor = "A lightweight support lattice. These hold our station together.",
    },
    smooth = {
        group = "lattice",
        with = { "lattice", "catwalk" },
        -- tg joins open floors too (lattice.dm:16); ours have no group to
        -- name, so the flow list joins them by component instead.
        flow = {
            "station_base", "floor_tiles",
            "floor_tiles_large", "floor_tiles_half_h", "floor_tiles_half_v",
            "floor_tiles_edge_s", "floor_tiles_edge_n", "floor_tiles_edge_e", "floor_tiles_edge_w",
            "floor_tiles_corner_se", "floor_tiles_corner_nw", "floor_tiles_corner_ne", "floor_tiles_corner_sw",
            "textured_floor",
            "textured_floor_large", "textured_floor_half_h", "textured_floor_half_v",
            "textured_floor_edge_s", "textured_floor_edge_n", "textured_floor_edge_e", "textured_floor_edge_w",
            "textured_floor_corner_se", "textured_floor_corner_nw", "textured_floor_corner_ne", "textured_floor_corner_sw",
            "nonslip_floor",
            "catwalk_floor_iron", "catwalk_floor_iron_open",
            "catwalk_floor_smooth_iron", "catwalk_floor_smooth_iron_open",
            "catwalk_floor_maintenance", "catwalk_floor_maintenance_open",
            "catwalk_floor_titanium", "catwalk_floor_titanium_open",
        },
        sprites = "lattice",
    },
    build = {
        sound = "smash",
        -- Over a drop as well (openspace.dm:122-132): a hole in a deck, or the
        -- air beside a ship in flight.
        on = { "substrate:space", "substrate:open" },
        with = { rod = 1 },
        secs = 0.0,
        done = "You construct a lattice.",
    },
    transitions = {
        {
            sound = "smash",
            with = { rod = 1 },
            into = "replace_component:catwalk",
            done = "You construct a catwalk.",
        },
        {
            sound = "smash",
            with = { floor_tile = 1 },
            into = "replace_component:station_base",
        },
        {
            sound = "smash",
            tool = "cutters",
            yields = { rod = 1 },
            into = "remove_component",
            done = "Slicing lattice joints ...",
        },
    },
}
