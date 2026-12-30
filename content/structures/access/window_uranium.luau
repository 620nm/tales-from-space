-- One-sided directional uranium-silicate glass window (`shape = "face"`):
-- attenuates radiation across its edge while emitting steady gamma and alpha.
local def = require("@lib/access/directional_window").create({
    id = "window_uranium",
    name = "uranium window",
    sprite = "window_uranium",
    sheet = "uranium_sheet",
    grade = "plain",
    flavor = "A directional pane of heavy yellow-green uranium glass that shields "
        .. "external gamma rays while slowly irradiating adjacent tiles.",
})

-- 25 mm uranium-silicate glazing (75 kg/m2 uranium + 60 kg/m2 glass):
-- tau_gamma = 0.007899 * 75 + 0.006250 * 60 = 0.967 -> passes ~38.0% of 1 MeV gamma.
def.shielding = {
    { material = "uranium", kg_per_m2 = 75 },
    { material = "glass", kg_per_m2 = 60 },
}
def.emits = {
    gamma = 0.015,
    alpha = 0.10,
}

return def
