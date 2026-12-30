local def = require("@lib/access/firelock_profile").create("firelock")
-- 5 mm emergency steel fire shutter (7870 kg/m3) + 6 mm sight glass (2500 kg/m3).
def.shielding = {
    { material = "steel", kg_per_m2 = 40 },
    { material = "glass", kg_per_m2 = 15 },
}
return def
