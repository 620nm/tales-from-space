return {
    id = "sunward",
    name = "close solar orbit",
    kind = "space",
    gravity_m_s2 = 9.80665,
    background = "space_gas_backdrop",
    sink_k = 2.7,
    insolation = 2700,
    surface_temperature_k = 293.15,
    beyond = { below = "empty", above = "empty" },
    -- A ship's own map stands in the same sky (docs/gamemodes/skies.md "Aloft").
    variants = { aloft = "sunward" },
}
