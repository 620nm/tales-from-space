-- Pack-declared map parameters for map-authored climate defaults
-- (`docs/weather/schemas.md` in the engine).
type MapParameterKnob = {
    key: string,
    kind: "flag" | "number" | "choice" | "text" | "words" | "blend",
    label: string,
    default: (boolean | number | string)?,
    min: number?,
    max: number?,
    step: number?,
    options: { string }?,
    max_len: number?,
}

local PARAMETERS: { MapParameterKnob } = {
    {
        key = "initial_weather",
        kind = "choice",
        label = "lunatic/tfs:editor.map_param.initial_weather",
        default = "",
        options = { "", "clear", "rain", "snow", "storm", "cryo_warm_front" },
    },
    {
        key = "day_cycle",
        kind = "choice",
        label = "lunatic/tfs:editor.map_param.day_cycle",
        default = "",
        options = { "", "temperate_day" },
    },
    {
        key = "day_phase",
        kind = "number",
        label = "lunatic/tfs:editor.map_param.day_phase",
        default = 0.5,
        min = 0.0,
        max = 0.99,
        step = 0.05,
    },
}

return PARAMETERS
