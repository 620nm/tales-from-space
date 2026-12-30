-- One-sided directional glass window (`shape = "face"`).
-- tg: code/game/objects/structures/window.dm:1-290.
local def = require("@lib/access/directional_window").create({
    id = "window",
    name = "window",
    sprite = "window",
    sheet = "glass",
    grade = "plain",
    flavor = "A directional glass window.",
})
-- 16 mm tempered pressure glass (2500 kg/m3, CRC Handbook).
def.shielding = { { material = "glass", kg_per_m2 = 40 } }
return def
