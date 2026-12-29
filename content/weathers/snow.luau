-- Cold snowfall: -10 C air, moderate breeze, drifting water-ice flakes with
-- wind-lofted snow trails.
return {
    id = "snow",
    name = "Snow",
    temperature_k = 263.15,
    sink_k = 263.15,
    insolation = 0,
    sky_light = { color = "#D0DCF0", intensity = 0.72 },
    wind = { east_m_s = 3.0, north_m_s = 0.5, push = false, drift_scale = 1.0 },
    precipitation = {
        water_rain = { intensity = 0 },
        water_snow = {
            blend = "water_snow",
            kg_per_m2_s = 0.02,
            interval_s = 5,
            cap_m = 0.01,
            drift = { depth_m = 0.05, shelter_share = 0.5 },
            extinction_per_m = 0.28,
            intensity = 1.0,
            look = {
                tint = "#EEF6FF",
                particle_m = 0.025,
                fall_m_s = 1.1,
                particles_per_m2 = 45,
                style = "flake",
                loft = { flakes_per_kg = 350, height_m = 1.4, life_s = 1.5 },
            },
        },
    },
}
