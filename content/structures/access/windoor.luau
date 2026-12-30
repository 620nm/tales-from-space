local def = require("@lib/access/windoor_profile").create("standard")
-- 16 mm sliding glass door leaf (2500 kg/m3) + light steel track (~1 mm smeared).
def.shielding = {
    { material = "glass", kg_per_m2 = 40 },
    { material = "steel", kg_per_m2 = 8 },
}
return def
