-- Potassium iodide synthesis from dispenser potassium and bottled iodine.
--
-- interactions we use:
--   2 K + I2(s) -> 2 KI (potassium_iodide)
--
-- tg: `/datum/chemical_reaction/medicine/potass_iodide`, 2 potass_iodide from
-- 1 potassium + 1 iodine (recipes/medicine.dm:136-139). Because `iodine` is
-- diatomic I2 (253.81 g/mol, content/substances/iodine.luau), real
-- stoichiometry takes two potassium per I2 (`2 K + I2 -> 2 KI`), balancing
-- mass to 332.01 g/mol on both sides (same departure as `reactions/salt.luau`).
--
-- Uses the shared mixing bell (100/280/900/1000 K) so combining dispenser
-- potassium with crystals from `bottle.iodine` runs cleanly at room
-- temperature, with a gentle exotherm (3765 J/extent) that stays well below
-- iodine's 386.75 K melting point.
return {
    id = "potassium_iodide",
    reactants = { ["potassium:solid"] = 2.0, ["iodine:solid"] = 1.0 },
    products = { ["potassium_iodide:liquid"] = 2.0 },
    energy = 3765.0,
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
