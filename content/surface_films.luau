-- Conserved surface-film contamination defaults (the engine's
-- `docs/radiation/shielding-and-films.md` §5).
--
-- Every field of `defaults` is required when this file exists; clean entities
-- carry no film component at zero per-tick cost. Individual items, structures,
-- machines, or body plans may override any subset via `surface_film = { ... }`
-- or opt out with `surface_film = false`.
return {
    defaults = {
        -- 2.0 mol/m2 of water is ~36 mL/m2 (~36 um damp film); gives ample
        -- headroom for trace radioisotope dust without truncating spills.
        max_moles_per_m2 = 2.0,
        -- Stepping into a puddle or dust pile picks up a quarter of loose film.
        pickup_fraction = 0.25,
        -- Touching an entity or item shares 30% of surface film.
        touch_share_fraction = 0.30,
        -- Each step sheds 5% onto the floor, leaving a trackable trail.
        shed_per_step_fraction = 0.05,
        -- Default wash/shower cycle removes 80% into the drain or wash water.
        wash_fraction = 0.80,
        -- Volatile films vent vapor to ambient air; non-volatile solids stay put.
        evaporates = true,
        -- Default surface area (m2) for un-overridden items and fixtures.
        surface_area_m2 = 0.5,
    },
}
