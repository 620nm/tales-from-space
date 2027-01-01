-- Area tags and kinds declared for map tagged_areas.
return {
    tags = {
        "exterior",
        "radiation_shelter",
        "room",
        "seam",
        "seam_east",
        "seam_landing_east",
        "seam_landing_west",
        "seam_west",
        "ship",
        -- On the panel's tile of a ship's design: which ship it is
        -- (lib/shuttles/berths.luau).
        "ship_courier",
        "ship_liner",
        "ship_tanker",
    },
    kinds = {
        room = {
            fields = {
                department = { schema = { kind = "str", max_bytes = 32 }, default = "" },
            },
        },
        ship = {
            fields = {
                hull = { schema = { kind = "str", max_bytes = 32 }, default = "" },
            },
        },
        seam = {
            fields = {
                target = { schema = { kind = "str", max_bytes = 64 }, default = "" },
                landing = { schema = { kind = "str", max_bytes = 64 }, default = "" },
            },
        },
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
