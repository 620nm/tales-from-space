local def = require("@lib/access/barrier_profile").create("shutters")
-- 15 mm roll-down steel shutter leaf (7870 kg/m3, CRC Handbook).
def.shielding = { { material = "steel", kg_per_m2 = 118 } }
return def
