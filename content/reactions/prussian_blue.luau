-- Prussian blue synthesis from dispenser-shelf iron, carbon, potassium, and
-- condensed ammonia under a seal.
--
-- interactions we use:
--   Fe + C + K + NH3(l) -> 2 prussian_blue (prussian_blue)
--
-- All four precursors sit on the standard dispenser shelf with zero collisions
-- against other pack reactions; `ammonia:liquid` requires a sealed bottle.
-- Shared mixing bell (100/280/900/1000 K) and neutral enthalpy keep ammonia
-- condensed while the batch finishes at room temperature.
return {
    id = "prussian_blue",
    reactants = {
        ["iron:solid"] = 1.0,
        ["carbon:solid"] = 1.0,
        ["potassium:solid"] = 1.0,
        ["ammonia:liquid"] = 1.0,
    },
    products = { ["prussian_blue:liquid"] = 2.0 },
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
