-- Heavy temperate storm: 12 C air, dim slate sky, strong pushing wind, heavy
-- streaking rain with splashes, and layered wind and rain ambient loops.
return {
    id = "storm",
    name = "Storm",
    temperature_k = 285.15,
    sink_k = 285.15,
    insolation = 0,
    sky_light = { color = "#788CA8", intensity = 0.42 },
    wind = {
        east_m_s = 12.0,
        north_m_s = -4.0,
        push = true,
        drift_scale = 2.0,
        audio = {
            sound = "weather_wind",
            gain = 0.55,
            muffled_gain = 0.20,
            muffled_cutoff_hz = 500.0,
        },
    },
    precipitation = {
        water_snow = { intensity = 0 },
        water_rain = {
            blend = "water_rain",
            kg_per_m2_s = 0.08,
            interval_s = 5,
            cap_m = 0.008,
            extinction_per_m = 0.35,
            intensity = 1.0,
            look = {
                tint = "#7CAAD8",
                particle_m = 0.018,
                fall_m_s = 8.5,
                particles_per_m2 = 75,
                style = "streak",
                streak_length_m = 0.55,
                splash = { tint = "#B8D8F0", size_m = 0.10, life_s = 0.20, per_impact = 3 },
            },
            audio = {
                sound = "weather_rain",
                gain = 0.70,
                muffled_gain = 0.25,
                muffled_cutoff_hz = 600.0,
            },
        },
    },
}
