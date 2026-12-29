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
        flow = { "station_base", "floor_tiles", "dark_floor" },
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
