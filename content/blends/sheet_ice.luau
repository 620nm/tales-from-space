-- A frozen sheet on the floor. A warmer surface would melt the ice, so
-- the map can use this profile only where the sheet stays frozen.
local DENSITY_G_PER_ML = 0.917 -- substances/water.luau
local MOLAR_MASS = 18.015

return {
    id = "sheet_ice",
    name = "Sheet ice",
    name_label = "lunatic/tfs:blends.sheet_ice.name",
    rows = {
        { "water:solid", DENSITY_G_PER_ML * 1e6 / MOLAR_MASS },
    },
    temperature_k = 259.15,
    amount = "per_m3",
    usage = "terrain",
    terrain = { profile = "sheet_ice" },
}
