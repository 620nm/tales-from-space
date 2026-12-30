-- One-sided directional reinforced glass window (`shape = "face"`).
-- tg: code/game/objects/structures/window.dm:575-657.
local def = require("@lib/access/directional_window").create({
    id = "window_reinforced",
    name = "reinforced window",
    sprite = "rwindow",
    sheet = "rglass",
    grade = "reinforced",
    flavor = "A directional glass window reinforced with metal rods.",
})
-- 16 mm pressure glass (2500 kg/m3) + embedded steel rod lattice (~2.5 mm smeared, 7870 kg/m3).
def.shielding = {
    { material = "glass", kg_per_m2 = 40 },
    { material = "steel", kg_per_m2 = 20 },
}
return def
