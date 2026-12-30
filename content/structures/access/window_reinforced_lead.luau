-- One-sided directional rod-reinforced lead-silicate glass window (`shape = "face"`).
local def = require("@lib/access/directional_window").create({
    id = "window_reinforced_lead",
    name = "reinforced lead glass window",
    sprite = "window_reinforced_lead",
    sheet = "reinforced_lead_glass",
    grade = "reinforced",
    lead = true,
    flavor = "A directional pane of rod-reinforced amber lead-silicate glass for high-integrity radiation shielding.",
})
-- 25 mm high-lead shielding glass (5100 kg/m3) + embedded steel rod lattice (20 kg/m2).
def.shielding = {
    { material = "lead_glass", kg_per_m2 = 128 },
    { material = "steel", kg_per_m2 = 20 },
}
return def
