-- Loose, draggable metal grille unfastened from the deck (tg's grille.dm).
-- Screwdriver bolts it back into the `grille` turf component over deck plating;
-- cutters snip it back into two rods. Unbolted grilles take no glazing sheets.
local action_rules = require("@lib/action_rules")
local ui_label = require("@lib/ui_label")

return {
    id = "grille_unbolted",
    entity_class = "installed",
    visual_layer = "large_object",
    name_label = "lunatic/tfs:entity.grille_unbolted.name",
    name = "unbolted grille",
    sprite = "grille",
    occupancy = { "grille" },
    structural_response = {
        capacity = 14,
        impact = 1,
        absorb = 2,
        thresholds = {
            {
                id = "destroyed",
                remaining = 0,
                becomes = {
                    despawn = true,
                    drops = { { prototype = "rod", quantity = 2 } },
                },
            },
        },
    },
    -- Matches `grille` composition component (~1 mm smeared steel mesh).
    shielding = { { material = "steel", kg_per_m2 = 8 } },
    motion_response = {
        mass = 50.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.45,
        public_contacts = true,
    },
    states = { "unbolted" },
    loose = { "unbolted" },
    examine = {
        flavor = "A metal mesh grille, unbolted from the deck.",
    },
    transitions = {
        {
            sound = "smash",
            at = "unbolted",
            tool = "screwdriver",
            into = "add_component:grille",
            -- Match `grille.luau`'s `build.on = { "component:station_base" }`:
            -- `floor_tiles` and `reinforcement` hide `station_base` disclosure
            -- while still standing exclusively on deck plating, so check both
            -- bare plating and plated floor covers and refuse space, lattice,
            -- catwalks, and glass floors.
            refuse = {
                {
                    when = {
                        ["not"] = {
                            any = {
                                action_rules.fact("target.has_component", "station_base"),
                                action_rules.fact("target.has_component", "floor_tiles"),
                                action_rules.fact("target.has_component", "reinforcement"),
                                action_rules.fact("target.has_component", "grid_cover"),
                            },
                        },
                    },
                    label = ui_label.pack("lunatic/tfs:structures.grille_unbolted.needs_deck"),
                },
            },
            done = "You fasten the grille to the floor.",
        },
        {
            sound = "smash",
            at = "unbolted",
            tool = "cutters",
            secs = 1.0,
            yields = { rod = 2 },
            gone = true,
            start = "You start snipping the grille apart.",
            done = "The grille comes apart.",
        },
    },
}
