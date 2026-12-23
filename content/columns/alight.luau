-- The spark latch: a tile is alight while this column is held.
-- The fires in reactions/*_fire.luau, plasma's excepted, require it, so a
-- warm room of vapor does not start burning by itself; an ignition source
-- sets the column and the fire then sustains itself on fuel and heat. A gas
-- past its autoignition temperature burns without it
-- (reactions/autoignition/), and its flame sets it.
--
-- Like `atmos_resin` (columns/atmos_resin.luau) it is a column rather
-- than a substance, but it does not fade per pass.
return {
    id = "alight",
    name = "Alight",
    decay_per_pass = 0,
}
