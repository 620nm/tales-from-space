-- The finished EVA catwalk, still fixed and passable. Canonical
-- description, art, two-rod refund, and one-way smoothing are
-- code/game/objects/structures/lattice.dm:107-142; rod construction
-- and floor tiling are code/game/turfs/open/_open.dm:606-652.
-- Removing the support takes its cables and any fitting they belong to.
-- Replacing the support with station base preserves the runs.
return {
    id = "catwalk",
    entity_class = "installed",
    visual_layer = "support",
    name_label = "lunatic/tfs:entity.catwalk.name",
    name = "catwalk",
    sprite = "catwalk-0",
    occupancy = {},
    turf = "component:catwalk",
    examine = {
        flavor = "A catwalk for easier EVA maneuvering and cable placement.",
    },
    smooth = {
        group = "catwalk",
        -- tg's floors recognize the catwalk's announced group
        -- (lattice.dm:124-125); ours announce nothing, so the flow list
        -- joins floor and base tiles by component instead.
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
        sprites = "catwalk",
    },
    transitions = {
        {
            sound = "smash",
            with = { floor_tile = 1 },
            into = "replace_component:station_base",
        },
        {
            sound = "smash",
            tool = "cutters",
            yields = { rod = 2 },
            into = "remove_component",
            composition_transition = "remove_catwalk",
            done = "Slicing catwalk joints ...",
        },
    },
}
