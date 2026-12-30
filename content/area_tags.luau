-- Area tags declared for map tagged_areas.
return {
    tags = {
        "radiation_shelter",
        "seam_east",
        "seam_landing_east",
        "seam_landing_west",
        "seam_west",
        -- On the panel's tile of a ship's design: which ship it is
        -- (lib/shuttles/berths.luau).
        "ship_courier",
        "ship_liner",
        "ship_tanker",
    },
    radiation = {
        -- Designated shelters block external radiation regardless of roof mass
        -- (docs/RADIATION.md).
        radiation_shelter = {
            resistance = {
                all = { factor = 0.0 },
            },
            affects_transit = false,
        },
    },
}
