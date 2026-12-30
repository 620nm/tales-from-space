-- A low wall along one edge of a roof (docs/turfs/roofing.md). It stops a
-- walker; air, sight and anything in flight go over it.
return {
    id = "roof_parapet",
    entity_class = "installed",
    visual_layer = "large_object",
    -- The near wall stands in front of whoever is on its tile.
    facing_visual_layers = { south = "above_mob" },
    name_label = "lunatic/tfs:entity.roof_parapet.name",
    name = "parapet",
    sprite = "roof_parapet_s",
    shape = "face",
    facings = { "south", "west", "north", "east" },
    default_props = { dir = "south" },
    layers = { south = { "low_rail" } },
    structural_response = {
        capacity = 30,
        impact = 1,
        absorb = 0,
        thresholds = {
            {
                id = "destroyed",
                remaining = 0,
                becomes = {
                    despawn = true,
                    drops = { { prototype = "metal", quantity = 1 } },
                },
            },
        },
    },
    -- Waist-high steel parapet edge (~5 mm height-averaged steel, 7870 kg/m3).
    shielding = { { material = "steel", kg_per_m2 = 40 } },
    states = { "whole" },
    -- The editor's picture; in play the edge joins draw it.
    facing_sprites = {
        whole = {
            north = "roof_parapet_n",
            east = "roof_parapet_e",
            south = "roof_parapet_s",
            west = "roof_parapet_w",
        },
    },
    edge_join = { group = "roof_parapet", sprites = "roof_parapet" },
    examine = {
        flavor = "A low wall around the edge of a roof.",
    },
}
