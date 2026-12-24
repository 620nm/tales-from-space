-- The sky a ship flies in over `airless_ground`: the same air and gravity, and
-- nothing underneath (docs/gamemodes/skies.md "Aloft").
return {
    id = "airless_ground_aloft",
    name = "Above airless ground",
    kind = "terrestrial",
    meets = { "gravity" },
    gravity_m_s2 = 9.80665,
    background = "space_backdrop",
    sink_k = 2.7,
    insolation = 0,
    surface_temperature_k = 259.15,
    beyond = { below = "empty", above = "empty" },
}
