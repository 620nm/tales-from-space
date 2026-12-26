-- At 200 K, water ice surrounds basins of thick black tholin slurry.
-- The 1.5 bar nitrogen and methane sky carries toxic hydrogen cyanide
-- vapor and snow. There is no oxygen.
--
-- Balanced like `mars_surface`: `sink_k` equals `surface_temperature_k` and
-- `insolation` is 0, so dry ground sleeps.
--
-- Its air layers and its snow are `lib/cryo_sky.luau`.
local cryo_sky = require("@lib/cryo_sky")

return {
    id = "cryo_hydrocarbon",
    name = "Cryo-hydrocarbon world",
    kind = "terrestrial",
    meets = { "gravity" },
    gravity_m_s2 = 9.80665,
    sink_k = 200.0,
    insolation = 0,
    surface_temperature_k = 200.0,
    atmosphere = cryo_sky,
    -- The ground generated under a map: sheet ice on top, ice bedrock
    -- below and wherever a map's `rock` hint stands one up.
    ground = { surface = "sheet_ice", deep = "ice_bedrock", rock = "ice_bedrock" },
    beyond = { below = "closed", above = "empty" },
    sides_open_from = 0,
    -- A ship's own map takes this sky over this world, from the ground up
    -- (docs/gamemodes/skies.md "Aloft").
    variants = { aloft = "cryo_hydrocarbon_aloft" },
    climb = { { variant = "aloft" } },
}
