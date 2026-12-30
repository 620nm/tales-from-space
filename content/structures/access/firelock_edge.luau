local def = require("@lib/access/firelock_profile").create("firelock_edge")
-- Directional edge firelock leaf: 5 mm steel + 6 mm sight glass.
def.shielding = {
    { material = "steel", kg_per_m2 = 40 },
    { material = "glass", kg_per_m2 = 15 },
}
return def
