-- Cryo-hydrocarbon warm front: retempers existing base (`cryo_air`) and
-- lowland (`cryo_low_air`) layers to 240 K without overriding their blend, and
-- halts hydrogen cyanide snowfall.
return {
    id = "cryo_warm_front",
    name = "Cryo warm front",
    temperature_k = 240.0,
    sink_k = 240.0,
    insolation = 0,
    precipitation = {
        hcn_snow = { intensity = 0 },
    },
}
