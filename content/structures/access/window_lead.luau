-- One-sided directional lead-silicate glass window (`shape = "face"`).
local def = require("@lib/access/directional_window").create({
    id = "window_lead",
    name = "lead glass window",
    sprite = "window_lead",
    sheet = "lead_glass",
    grade = "plain",
    flavor = "A directional pane of thick amber lead-silicate glass that attenuates ionizing radiation.",
})
-- 25 mm Schott RS-520-class high-lead shielding glass (5100 kg/m3 -> 127.5 kg/m2).
def.shielding = { { material = "lead_glass", kg_per_m2 = 128 } }
return def
