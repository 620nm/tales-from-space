-- Staff weather: switch a map instance's live weather to a pack preset, with
-- an optional ramp duration in seconds (`over`).
local weather = {}

type StaffResult = boolean | { refused: string }

local PRESETS: { string } = table.freeze({
    "clear",
    "rain",
    "snow",
    "storm",
    "cryo_warm_front",
    "radiation_storm",
})

local function resolve_target_map(ev: StaffActionPayload): (string | TileAddress)?
    if ev.at ~= nil then
        return ev.at
    end
    local operator = ev.operator
    if operator ~= nil then
        local body = operator.body
        if body ~= nil then
            local site = body.site or body.tile
            if site ~= nil then
                return site
            end
        end
    end
    local join = sim.join_instance()
    if join ~= nil then
        local logical = join.logical
        if logical ~= nil then
            return logical
        end
        return join:tile(0, 0)
    end
    return nil
end

local function zero_sky_radiation(target_map: string | TileAddress): { [string]: number }?
    local cleared: { [string]: number } = {}
    local found = false
    for _, src in sim.radiation.sources(target_map) do
        if src.origin == "sky" and src.watts > 0.0 then
            cleared[src.kind] = 0.0
            found = true
        end
    end
    return if found then cleared else nil
end

local function apply_preset(preset: string, ev: StaffActionPayload): StaffResult
    local target_map = resolve_target_map(ev)
    if target_map == nil then
        return { refused = "lunatic/tfs:staff.weather_no_map" }
    end
    local opts: WeatherSetOptions? = nil
    local raw_over: unknown = if ev.args ~= nil then ev.args.over else nil
    if type(raw_over) == "number" then
        local over_opts: WeatherSetOptions = { over = raw_over }
        opts = over_opts
    end
    local refusal = sim.weather.set(target_map, preset, opts)
    if refusal ~= nil then
        return { refused = "lunatic/tfs:staff.weather_refused" }
    end
    if preset == "clear" then
        local cleared = zero_sky_radiation(target_map)
        if cleared ~= nil then
            local rad_clear: { [any]: any } = { radiation = cleared }
            sim.weather.set(target_map, rad_clear, opts)
        end
    end
    return true
end

local function make_handler(preset: string): (StaffActionPayload) -> StaffResult
    return function(ev: StaffActionPayload): StaffResult
        return apply_preset(preset, ev)
    end
end

function weather.register(): ()
    for _, preset in PRESETS do
        local action = sim.define("staff_action", "lunatic/tfs:weather_" .. preset, {
            requires = "tfs_staff.weather",
            label_key = "lunatic/tfs:staff.weather_" .. preset,
            description_key = "lunatic/tfs:staff.weather_" .. preset .. "_help",
            group = "weather",
            confirm = false,
            target = "none",
            args = {
                over = { type = "number", optional = true },
            },
        })
        action:handle("staff.action", { kind = "replace" }, make_handler(preset))
    end
end

return weather
