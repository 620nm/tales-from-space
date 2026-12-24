return {
    id = "cold_outdoors",
    name = "Cold outdoors",
    kind = "terrestrial",
    meets = { "gravity" },
    gravity_m_s2 = 9.80665,
    sink_k = 259.15,
    insolation = 0,
    surface_temperature_k = 259.15,
    atmosphere = { blend = "refrigerated_air" },
    -- The ground generated under a map: `surface` tops each column, `deep`
    -- lies under it, and a map's `rock` hint (rosters/ground_roles.luau) is
    -- the bedrock named here.
    ground = { surface = "sheet_ice", deep = "basalt_ground", rock = "basalt_ground" },
    beyond = { below = "closed", above = "empty" },
    sides_open_from = 0,
    -- A ship's own map takes this sky over this world, from the ground up
    -- (docs/gamemodes/skies.md "Aloft").
    variants = { aloft = "cold_outdoors_aloft" },
    climb = { { variant = "aloft" } },
}
