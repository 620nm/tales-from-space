-- Ten-minute temperate diurnal cycle with midnight, dawn, noon, and dusk
-- phase marks (`docs/weather/schemas.md` in the engine).
return {
    id = "temperate_day",
    name = "Temperate day",
    period_s = 600.0,
    keyframes = {
        {
            phase = 0.0,
            temperature_offset_k = -8.0,
            sink_offset_k = -12.0,
            insolation_factor = 0.0,
            sky_light_factor = 0.03,
            sky_light_tint = "#305090",
        },
        {
            phase = 0.25,
            temperature_offset_k = -2.0,
            sink_offset_k = -4.0,
            insolation_factor = 0.35,
            sky_light_factor = 0.45,
            sky_light_tint = "#FFD0A0",
        },
        {
            phase = 0.5,
            temperature_offset_k = 6.0,
            sink_offset_k = 4.0,
            insolation_factor = 1.0,
            sky_light_factor = 1.0,
            sky_light_tint = "#FFFFFF",
        },
        {
            phase = 0.75,
            temperature_offset_k = 1.0,
            sink_offset_k = -3.0,
            insolation_factor = 0.30,
            sky_light_factor = 0.40,
            sky_light_tint = "#FFB888",
        },
    },
    marks = {
        { name = "midnight", phase = 0.0 },
        { name = "dawn", phase = 0.25 },
        { name = "noon", phase = 0.5 },
        { name = "dusk", phase = 0.75 },
    },
}
