-- Water: the one substance on the station that is solid, liquid and gas
-- all in the same file.
--
-- It is the only member of the ported roster with a FULL phase curve,
-- and that is the whole of what makes it interesting. Everything else
-- here is `gas_only` — tg models no condensation for any of its atmos
-- gases — so water is where the engine's melting, boiling, condensing
-- and freezing actually run.
--
-- Physics:
--   * molar mass 18.015 g/mol.
--   * cv per phase, three measured numbers: ice 38, liquid 75.3, steam
--     26.9 J/(mol·K). Steam departs from tg's `water_vapor`, 40
--     (gas_types.dm), which no real steam reaches below 1600 K. They live
--     in lib/matter/water_energy.luau, which says where each is from.
--   * melts at 273.15 K, boils at 373.15 K, latent heats 6 010 and
--     40 660 J/mol. The engine derives the phase reference offsets from
--     these four numbers so a transition is energy-neutral and
--     temperature is continuous across it (docs/MATTER.md §4).
--   * densities 0.917 (ice) and 1.0 (liquid) g/mL, which is what makes
--     a puddle displace air in a sealed vessel.
--
-- **tg's seventh gas, `water_vapor`, is not here: it IS this file's gas
-- row.** tg needs a separate id: tg's gas mixtures and tg's reagents
-- are two unrelated systems that cannot name the same substance.
-- Here one substance carries all three phases, so a twin
-- would be a second name for one molecule — two ids to filter for, two
-- rows on an analyzer, and a fire whose humidity could never rain out
-- because the thing it made had no liquid phase.
--
-- tg: /datum/reagent/water, `color = "#AAAAAA77"` (other_reagents.dm:
-- 117). The trailing 77 is BYOND's alpha byte and is DROPPED: color
-- here is a three-byte multiply with no alpha of its own
-- (crates/lunatic-core/src/color.rs), so water tints its fill the same
-- gray tg does and simply does not thin it.
--
-- `visible.tint` is STEAM: the color water wears in its gas phase,
-- which is what a boiled beaker gives off and what a plasma fire makes.
-- Almost white with the faintest blue in it (0.90/0.93/0.97 in the old
-- renderer): fog reads as a thinning of the room rather than a color
-- laid over it, which is the only way a hazard overlay can sit on top
-- of a corridor without hiding what is in it. Renderers ask per phase,
-- so a puddle is never mistaken for a cloud.
local water_energy = require("@lib/matter/water_energy")

return {
    id = "water",
    name = "water",
    molar_mass = 18.015,
    cv = water_energy.CV,
    phase = water_energy.PHASE,
    density = { solid = 0.917, liquid = 1.0 },
    -- Real water mass attenuation and fast-neutron removal (`content/radiations.luau`).
    shielding_material = "water",
    -- How it flows (docs/chemistry/substances.md, `flow`): gravity
    -- spreads a puddle, viscosity sets how fast, and surface tension
    -- against the angle it stands at decides how thin the film can get
    -- before it stops. Water is thin and beads: it runs across a deck in
    -- seconds and leaves about three millimeters on every tile it
    -- crossed, which is why a spill here is a chore rather than a stain.
    flow = {
        -- mPa*s at 20 C (CRC Handbook 97th ed. / NIST WebBook).
        viscosity = 1.002,
        -- mN/m at 20 C (CRC Handbook 97th ed. / NIST WebBook).
        surface_tension = 72.8,
        -- Degrees on a painted deck: a content judgment, not a measurement.
        contact_angle = 75,
    },
    -- A frozen water blend lays a sheet of ice on the floor.
    terrain = { solid = "sheet_ice" },
    color = "#AAAAAA",
    -- What water LOOKS LIKE on a deck (docs/chemistry/substances.md).
    -- The shared `puddle` ladder is neutral gray art, so the liquid
    -- layer's tint carries the blue; `color` above stays the gray the
    -- reading panels use. Ice keeps the shared crystalline silhouette,
    -- in the pale blue the terrestrial art's ice sheet is drawn for.
    appearance = {
        liquid = { profile = "puddle", tint = "#5F9BD5" },
        solid = { profile = "crystalline", tint = "#D4EFF7" },
    },
    visible = { mol_per_m3 = 0.25, factor = 20, tint = "#E6EDF7", visual_layer = "gas_haze" },
    -- Where this sits in a tool that offers every substance there is
    -- (docs/MAP-PROPERTIES.md, the recipe panel). Authored as vapor: a humid
    -- room, which condenses out on the first atmos pass exactly as it
    -- should.
    relevance = 50,
    -- Liquid in a beaker and vapor over a burner: gas whenever a room is
    -- hot or thin enough, and nothing a station scrubs on principle.
    group = "volatile",
    -- What a placard says about this substance alone
    -- (docs/chemistry/substances.md, `hazard`).
    -- NFPA 704 for water.
    hazard = { health = 0, fire = 0, instability = 0 },
}
