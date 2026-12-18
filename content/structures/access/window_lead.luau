-- One-sided directional lead-silicate glass window (`shape = "face"`).
return require("@lib/access/directional_window").create({
    id = "window_lead",
    name = "lead glass window",
    sprite = "window_lead",
    sheet = "lead_glass",
    grade = "plain",
    flavor = "A directional pane of thick amber lead-silicate glass that attenuates ionizing radiation.",
})
