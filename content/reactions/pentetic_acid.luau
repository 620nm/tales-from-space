-- Pentetic acid (DTPA) synthesis from dispenser-shelf precursors under a seal.
--
-- interactions we use:
--   NH3(l) + Cl2(l) + C + NaCl -> 2 pentetic_acid (pentetic_acid)
--
-- tg: `/datum/chemical_reaction/medicine/pen_acid` takes fuel, ammonia,
-- formaldehyde, salt, and cyanide (recipes/medicine.dm:141-144). Formaldehyde
-- is not on this shelf, cyanide is a cryo-world hazard, and combining
-- `ammonia:liquid` with `ethanol:liquid` already claims `diethylamine`.
-- Replacing those legs with dispenser-shelf `chlorine:liquid` and
-- `carbon:solid` alongside `ammonia:liquid` and `salt:solid` keeps all four
-- precursors on the standard shelf with zero side-reaction collisions; both
-- condensable gases require a sealed bottle.
--
-- Shared mixing bell (100/280/900/1000 K) and neutral enthalpy so the bottle's
-- liquid ammonia and chlorine stay condensed through completion.
return {
    id = "pentetic_acid",
    reactants = {
        ["ammonia:liquid"] = 1.0,
        ["chlorine:liquid"] = 1.0,
        ["carbon:solid"] = 1.0,
        ["salt:solid"] = 1.0,
    },
    products = { ["pentetic_acid:liquid"] = 2.0 },
    energy = 0.0,
    rate = {
        bell = {
            temp_min = 100.0,
            opt_lo = 280.0,
            opt_hi = 900.0,
            temp_max = 1000.0,
            exponent = 2.0,
            -- Rescaled for the activity law: 0.05 / 8 (docs/CHEMISTRY.md §5).
            base_rate = 0.00625,
        },
    },
}
