-- Crude oil is a bulk cargo blend. See docs/PETROCHEMISTRY.md for its units.
return {
    id = "crude_oil",
    name = "crude oil",
    molar_mass = 200.0,
    cv = 100.0,
    phase = { unmodeled = "liquid" },
    density = { liquid = 0.80 },
    -- Spills wet the deck like naphtha but spread more slowly.
    flow = {
        viscosity = 10.0,
        surface_tension = 25.0,
        contact_angle = 15,
    },
    color = "#392738",
    group = "other",
}
