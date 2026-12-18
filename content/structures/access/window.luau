-- One-sided directional glass window (`shape = "face"`).
-- tg: code/game/objects/structures/window.dm:1-290.
return require("@lib/access/directional_window").create({
    id = "window",
    name = "window",
    sprite = "window",
    sheet = "glass",
    grade = "plain",
    flavor = "A directional glass window.",
})
