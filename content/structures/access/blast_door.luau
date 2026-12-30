local def = require("@lib/access/barrier_profile").create("blast_door")
-- Heavy armored steel (150 kg/m2) + plasteel (180 kg/m2) blast barrier.
def.shielding = {
    { material = "steel", kg_per_m2 = 150 },
    { material = "plasteel", kg_per_m2 = 180 },
}
return def
