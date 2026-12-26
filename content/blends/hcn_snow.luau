-- HCN snow: the fallout of the cryo-hydrocarbon world's base air
-- (environments/cryo_hydrocarbon.luau), cascading down into lower basins.
-- At 200 K the flakes fall as frost. They can sublime into the slightly
-- undersaturated air or melt indoors and release more toxic vapor.
--
-- A fallout reads only its rows' proportions and its temperature, and every
-- row must rest condensed at that temperature. `:solid` says what it is.
-- The amount is the solid's own density (0.9 g/mL over 27.025 g/mol,
-- the `hcn` substance) so the file reads as a meter of frost; the layer's
-- `kg_per_m2_s` sets how much falls. 200 K is the air it falls through, so a
-- flake lands with no heat to trade.
local DENSITY_G_PER_ML = 0.9
local MOLAR_MASS = 27.025

return {
    id = "hcn_snow",
    name = "HCN snow",
    rows = {
        { "hcn:solid", DENSITY_G_PER_ML * 1e6 / MOLAR_MASS },
    },
    temperature_k = 200.0,
    amount = "per_m3",
    usage = "internal",
}
