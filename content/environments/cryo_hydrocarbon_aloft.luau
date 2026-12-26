-- The sky a ship flies in over `cryo_hydrocarbon`: the same air and gravity, and
-- nothing underneath (docs/gamemodes/skies.md "Aloft").
local cryo_sky = require("@lib/cryo_sky")

return {
    id = "cryo_hydrocarbon_aloft",
    name = "Above the cryo-hydrocarbon world",
    kind = "terrestrial",
    meets = { "gravity" },
    gravity_m_s2 = 9.80665,
    background = "space_backdrop",
    sink_k = 200.0,
    insolation = 0,
    surface_temperature_k = 200.0,
    atmosphere = cryo_sky,
    beyond = { below = "empty", above = "empty" },
}
