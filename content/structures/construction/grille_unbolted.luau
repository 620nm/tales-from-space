-- Loose, draggable metal grille unfastened from the deck (tg's grille.dm).
-- Screwdriver bolts it back into the `grille` turf component; cutters snip it
-- back into two rods. Unbolted grilles take no glazing sheets.
return {
    id = "grille_unbolted",
    entity_class = "installed",
    visual_layer = "large_object",
    name_label = "lunatic/tfs:entity.grille_unbolted.name",
    name = "unbolted grille",
    sprite = "grille",
    occupancy = { "grille" },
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
