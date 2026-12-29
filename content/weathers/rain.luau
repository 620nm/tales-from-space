-- Overcast temperate rain: 22 C air (above the dry-air wet-bulb freezing
-- threshold so warm rain melts snow rather than refreezing it), light breeze,
-- streaking raindrops with ground splashes, and a looping rain ambient sound.
return {
    id = "rain",
    name = "Rain",
    temperature_k = 295.15,
    sink_k = 295.15,
    insolation = 0,
    sky_light = { color = "#B8C8DC", intensity = 0.65 },
    wind = { east_m_s = 2.0, north_m_s = -1.0, push = false, drift_scale = 1.0 },
    precipitation = {
        water_snow = { intensity = 0 },
        water_rain = {
            blend = "water_rain",
            kg_per_m2_s = 0.04,
            interval_s = 5,
            cap_m = 0.005,
            extinction_per_m = 0.15,
            intensity = 1.0,
            look = {
                tint = "#88B8E8",
                particle_m = 0.015,
                fall_m_s = 6.0,
                particles_per_m2 = 45,
                style = "streak",
                streak_length_m = 0.35,
                splash = { tint = "#B8D8F0", size_m = 0.08, life_s = 0.18, per_impact = 2 },
            },
            audio = {
                sound = "weather_rain",
                gain = 0.45,
                muffled_gain = 0.18,
                muffled_cutoff_hz = 650.0,
            },
        },
    },
}
