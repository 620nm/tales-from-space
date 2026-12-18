-- The upper air of the cryo-hydrocarbon world, the sky over every level the
-- environment's low stratum does not claim: 1.5 bar at 94 K, nitrogen with
-- 5 % methane (environments/cryo_hydrocarbon.luau).
--
-- `methane:gas` is spelled out because methane rests liquid at 94 K and one
-- atmosphere (the engine's one-atmosphere rest rule puts its boil near
-- 113 K), so an unsuffixed row would paint the sky with a puddle. Nitrogen
-- boils near 77 K and rests gas here without one.
--
-- The 7.5 kPa of methane is well below saturation at 94 K. The loader
-- checks the air against the phase curve in
-- `content/substances/petrochemicals/methane.luau`.
--
-- `per_m3` gives the molar density of each gas from its partial pressure, p/RT.
local R = 8.314
local T = 94.0
local TOTAL_PA = 150000.0
local METHANE_PA = 7500.0

return {
    id = "cryo_air",
    name = "Cryo-hydrocarbon air",
    rows = {
        { "n2", (TOTAL_PA - METHANE_PA) / (R * T) },
        { "methane:gas", METHANE_PA / (R * T) },
    },
    temperature_k = T,
    amount = "per_m3",
    usage = "internal",
}
