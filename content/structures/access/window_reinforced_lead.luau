-- One-sided directional rod-reinforced lead-silicate glass window (`shape = "face"`).
return require("@lib/access/directional_window").create({
    id = "window_reinforced_lead",
    name = "reinforced lead glass window",
    sprite = "window_reinforced_lead",
    sheet = "reinforced_lead_glass",
    grade = "reinforced",
    lead = true,
    flavor = "A directional pane of rod-reinforced amber lead-silicate glass for high-integrity radiation shielding.",
})
