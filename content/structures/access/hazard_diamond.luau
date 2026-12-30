-- The hazard diamond: a placard bolted beside a store, saying what is
-- in the store.
--
-- A mounted structure rather than a machine: no power, no network, no
-- panel. Its initialization script (`content/fixtures/hazard_diamond.luau`)
-- reads the Matter Blend its placement names once via `sim.blend.hazard`
-- and writes the overlay stack through `sim.appearance.set_layers`, so it
-- says what was PUT in the chamber — an instrument that tracked the room
-- would be a gauge, and this station already has those.
return {
    id = "hazard_diamond",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.hazard_diamond.name",
    name = "hazard diamond",
    sprite = "nfpa_704_placard",
    mount = true,
    script = "hazard_diamond",
    category = "decals/signs",
    appearance = {
        mounted = {
            north = "nfpa_704_placard_n",
            south = "nfpa_704_placard_s",
            east = "nfpa_704_placard_e",
            west = "nfpa_704_placard_w",
        },
        layers = {
            "nfpa_704_health_0",
            "nfpa_704_health_1",
            "nfpa_704_health_2",
            "nfpa_704_health_3",
            "nfpa_704_health_4",
            "nfpa_704_fire_0",
            "nfpa_704_fire_1",
            "nfpa_704_fire_2",
            "nfpa_704_fire_3",
            "nfpa_704_fire_4",
            "nfpa_704_reactivity_0",
            "nfpa_704_reactivity_1",
            "nfpa_704_reactivity_2",
            "nfpa_704_reactivity_3",
            "nfpa_704_reactivity_4",
            "nfpa_704_special_skull",
            "nfpa_704_special_radioactive",
            "nfpa_704_special_biohazard",
            "nfpa_704_special_water_reactive",
            "nfpa_704_special_asphyxiant",
            "nfpa_704_special_oxidizer",
        },
    },
    placement = {
        blend = {
            field = "lunatic/tfs:placard_blend",
            kind = "blend",
            default = "",
            label = "lunatic/tfs:editor.hazard_diamond.blend",
        },
    },
    build = {
        sound = "smash",
        on = { "component:wall", "component:reinforced_wall", "component:lead_wall" },
        with = { metal = 1 },
        secs = 2.0,
        start = "You start bolting the placard to the wall.",
        done = "The placard is up.",
    },
    -- It comes down the way it went up, and the sheet comes back: a
    -- placard bolted to a wall must not spend the tile it stands on for
    -- the rest of the shift.
    transitions = {
        {
            sound = "smash",
            tool = "screwdriver",
            secs = 2.0,
            gone = true,
            yields = { metal = 1 },
            start = "You start unscrewing the placard.",
            done = "The placard comes off the wall.",
        },
    },
    examine = {
        flavor = "A four-quadrant hazard placard, painted to match what "
            .. "the chamber behind it was charged with.",
    },
}
