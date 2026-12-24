-- The sky a ship flies in over `warm_outdoors`: the same air and gravity, and
-- nothing underneath (docs/gamemodes/skies.md "Aloft").
return {
    id = "warm_outdoors_aloft",
    name = "Above the warm outdoors",
    kind = "terrestrial",
    meets = { "gravity" },
    gravity_m_s2 = 9.80665,
    background = "space_backdrop",
    sink_k = 293.15,
    insolation = 0,
    surface_temperature_k = 293.15,
    atmosphere = { blend = "breathable_air" },
    beyond = { below = "empty", above = "empty" },
}
