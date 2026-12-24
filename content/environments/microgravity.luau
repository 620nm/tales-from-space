return {
    id = "microgravity",
    name = "microgravity",
    kind = "space",
    gravity_m_s2 = 0,
    background = "space_backdrop",
    sink_k = 2.7,
    insolation = 0,
    surface_temperature_k = 293.15,
    beyond = { below = "empty", above = "empty" },
    -- A ship's own map stands in the same sky (docs/gamemodes/skies.md "Aloft").
    variants = { aloft = "microgravity" },
}
