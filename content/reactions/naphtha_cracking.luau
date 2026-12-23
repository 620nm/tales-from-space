-- Naphtha cracking: naphtha split by heat alone into plastic feedstock, fuel
-- gas and coke. docs/PETROCHEMISTRY.md owns the route.
--
-- interactions we use:
--   4 C8H16 -> 3 (CH2)8 + 4 CH4 + 4 C (naphtha_cracking)
--
-- Balance: 32 C and 64 H on both sides (24 + 4 + 4 C, 48 + 16 H), with resin
-- read as naphtha's own CH2 units; 448.88 g in, 448.88 g out.
--
-- By mass that is 75.0 % feedstock, 14.3 % methane and 10.7 % coke. The
-- split is a convention: a real naphtha cracker makes ethylene, propylene
-- and butadiene (43 % of the feed in one patent example) beside aromatic
-- gasoline and fuel oil, none of which has a substance here. Resin and coke
-- carry all of it.
--
-- Window: patent examples of naphtha steam cracking run coil outlets of
-- 780-865 C, 1053-1138 K. The bell starts above the 920 K end of `ash`, so
-- no temperature does both.
--
-- Rate: those coils hold the feed about 0.5 s, so the rate is set past the
-- conservation clamp for any batch up to 4 L: one holder step cracks it all.
--
-- Energy: 0, as its neighbors are (reactions/naphtha.luau). Splitting to
-- olefins takes heat and joining them into resin gives it back; the furnace
-- pays for warming the feed.
return {
    id = "naphtha_cracking",
    reactants = { ["naphtha:liquid"] = 4.0 },
    products = {
        ["polymer_resin:solid"] = 3.0,
        ["methane:gas"] = 4.0,
        ["carbon:solid"] = 4.0,
    },
    energy = 0.0,
    rate = {
        bell = {
            temp_min = 950.0,
            opt_lo = 1050.0,
            opt_hi = 1150.0,
            temp_max = 1250.0,
            exponent = 2.0,
            base_rate = 1.0,
        },
    },
}
