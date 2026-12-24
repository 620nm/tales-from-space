-- The sky a ship flies in over `mars_surface`: the same air and gravity, and
-- nothing underneath (docs/gamemodes/skies.md "Aloft").
return {
    id = "mars_surface_aloft",
    name = "Above Mars",
    kind = "terrestrial",
    meets = { "gravity" },
    gravity_m_s2 = 3.72,
    background = "space_backdrop",
    sink_k = 210.0,
    insolation = 0,
    surface_temperature_k = 210.0,
    atmosphere = { blend = "thin_co2_air" },
    beyond = { below = "empty", above = "empty" },
}
