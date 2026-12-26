-- Pure slurry fills the carved sea and standing pools. A cubic meter
-- holds a million mL at the liquid density of tholin_slurry.
local SLURRY_G_PER_MOL = 239.41
local SLURRY_G_PER_ML = 1.05
local MOL_PER_M3 = 1e6 * SLURRY_G_PER_ML / SLURRY_G_PER_MOL

return {
    id = "hydrocarbon_sea",
    name = "Tholin slurry sea",
    name_label = "lunatic/tfs:blends.hydrocarbon_sea.name",
    rows = {
        { "tholin_slurry:liquid", MOL_PER_M3 },
    },
    temperature_k = 200.0,
    amount = "per_m3",
    usage = "terrain",
    terrain = { profile = "hydrocarbon_sea" },
}
