-- Installed uranium bulkhead: 3.0 cm solid uranium lining (568 kg/m2) over a
-- steel girder frame (40 kg/m2). Authored as an installed `Structure` rather
-- than a turf component because turf components cannot declare `emits`: it
-- simultaneously blocks >99% of incoming 1 MeV gamma rays and steadily
-- irradiates adjacent tiles.
local welding = require("@lib/welding")

return {
    id = "uranium_wall",
    entity_class = "installed",
    visual_layer = "cover",
    name_label = "lunatic/tfs:entity.uranium_wall.name",
    name = "uranium wall",
    sprite = "uranium_wall-0",
    occupancy = { "wall" },
    smooth = {
        group = "uranium_walls",
        with = { "uranium_walls" },
        flow = { "wall", "reinforced_wall", "lead_wall", "titanium_wall" },
        sprites = "uranium_wall",
    },
    -- 3.0 cm solid uranium (18950 kg/m3 * 0.030 m = 568.5 kg/m2) + 5 mm steel frame (40 kg/m2):
    -- tau_gamma = 0.007899 * 568 + 0.005995 * 40 = 4.727 -> passes ~0.89% of 1 MeV gamma.
    shielding = {
        { material = "uranium", kg_per_m2 = 568 },
        { material = "steel", kg_per_m2 = 40 },
    },
    floor_shielding = {
        { material = "uranium", kg_per_m2 = 568 },
        { material = "steel", kg_per_m2 = 40 },
    },
    -- Bulkhead emission (0.25 W internal gamma -> ~0.0235 W escaped past half-wall
    -- self-attenuation, reading ~5.7 uGy/s = 20.6 mGy/h at 1 m) + surface alpha.
    emits = {
        gamma = 0.25,
        alpha = 0.50,
    },
    examine = {
        flavor = "A steel-framed bulkhead plated with 3 cm of solid uranium "
            .. "(568 kg/m2 U, 40 kg/m2 steel). It stops over ninety-nine "
            .. "percent of incoming hard gamma rays while irradiating nearby "
            .. "compartments itself.",
    },
    transitions = {
        {
            sound = "smash",
            tool = "welder",
            hint = welding.lit(),
            secs = 10.0,
            fuel = 0.3,
            gone = true,
            leaves = "girder",
            yields = { uranium_sheet = 2 },
            start = "lunatic/tfs:entity.uranium_wall.slice.start",
            done = "lunatic/tfs:entity.uranium_wall.slice.done",
        },
    },
}
