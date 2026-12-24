-- The sky a ship flies in over `cold_outdoors`: the same air and gravity, and
-- nothing underneath (docs/gamemodes/skies.md "Aloft").
return {
    id = "cold_outdoors_aloft",
    name = "Above the cold outdoors",
    kind = "terrestrial",
    meets = { "gravity" },
    gravity_m_s2 = 9.80665,
    background = "space_backdrop",
    sink_k = 259.15,
    insolation = 0,
    surface_temperature_k = 259.15,
    atmosphere = { blend = "refrigerated_air" },
    beyond = { below = "empty", above = "empty" },
}
