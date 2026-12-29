-- Clear temperate weather: 20 C calm sky with full daylight and no active
-- precipitation.
return {
    id = "clear",
    name = "Clear",
    temperature_k = 293.15,
    sink_k = 293.15,
    insolation = 0,
    sky_light = { color = "#FFF8E8", intensity = 1.0 },
    wind = { east_m_s = 0.0, north_m_s = 0.0, push = false, drift_scale = 1.0 },
    precipitation = {
        water_rain = { intensity = 0 },
        water_snow = { intensity = 0 },
    },
}
