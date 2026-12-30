local def = require("@lib/access/windoor_profile").create("secure")
-- 16 mm reinforced glass door leaf (2500 kg/m3) + heavy steel frame (25 kg/m2).
def.shielding = {
    { material = "glass", kg_per_m2 = 40 },
    { material = "steel", kg_per_m2 = 25 },
}
return def
