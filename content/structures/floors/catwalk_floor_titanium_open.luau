-- Open titanium catwalk floor over station plating (tg catwalk_plating.dm:32-35,59-63,84-89).
return {
    id = "catwalk_floor_titanium_open",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.catwalk_floor_titanium_open.name",
    name = "open titanium catwalk floor",
    sprite = "catwalk_floor_titanium_open",
    turf = "component:catwalk_floor_titanium_open",
    transitions = {
        {
            sound = "crowbar",
            tool = "crowbar",
            into = "remove_component",
            yields = { catwalk_tile = 1 },
            done = "You pry up the catwalk floor tile.",
        },
    },
    examine = {
        flavor = "You can screw it to hide the contents beneath. There's a small crack on the edge of it.",
    },
}
