-- The pack's thermal FEEL constants: the numbers that decide how hard a
-- run of pipe pulls on the room over it. One home, so an item declares
-- them and a spec reads the same value back rather than spelling it a
-- second time.

return table.freeze({
    -- The conductivity the heat-exchange law is scaled by in air/space, 0..=1.
    -- tg's `WINDOW_HEAT_TRANSFER_COEFFICIENT`
    -- (__DEFINES/atmospherics/atmos_core.dm:122), copied verbatim.
    -- Raise it and a run drags the room faster; lower it and a freezer
    -- loop takes a shift to bite.
    radiator_coefficient = 0.1,

    -- Conduction coefficient when submerged in liquid, 0..=1. Derived for an
    -- ideal zero-wall-resistance compact 70 L heat-exchanger bundle submerged
    -- in nucleate-boiling water (h_o ≈ 20 kW/m²K, gas-side h_i ≈ 1 kW/m²K,
    -- UA ≈ 4.3-4.8 kW/K -> NTU ≈ 1.1-1.2 per 0.5 s pass -> k = 1 - e^-NTU ≈ 0.7).
    radiator_liquid_coefficient = 0.7,

    -- Room liquid volume (m³) at which a conducting length reaches full
    -- submersion (100 L = 10 cm depth on a 1 m² tile, covering the pipe).
    radiator_submersion_volume_m3 = 0.10,

    -- The deadband: nothing moves until run and room differ by this
    -- many kelvin. tg's `minimum_temperature_difference` is 20
    -- (he_pipes.dm:2) and that is too wide here -- a run parked 20 K
    -- off could neither warm nor cool an interior room enough to feel.
    -- At 1 K a run tracks the room instead of giving up short of it.
    radiator_deadband_k = 1,
})
