-- One-sided directional reinforced glass window (`shape = "face"`).
-- tg: code/game/objects/structures/window.dm:575-657.
return require("@lib/access/directional_window").create({
    id = "window_reinforced",
    name = "reinforced window",
    sprite = "rwindow",
    sheet = "rglass",
    grade = "reinforced",
    flavor = "A directional glass window reinforced with metal rods.",
})
