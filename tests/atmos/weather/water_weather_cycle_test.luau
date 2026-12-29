-- End-to-end temperate water weather cycle on `warm_outdoors`: clear starts
-- dry, rain deposits liquid puddles, snow deposits solid ice/snow, rain melts
-- snow back to liquid, clear evaporates puddles away, and the pack's staff
-- weather actions switch rain on and clear it again.
local MAP = [==[(
    name: "temperate water weather",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        'o': (composition: ()),
    },
    levels: [
        (
            rows: [
                "ooooo",
                "ooooo",
                "ooooo",
            ],
            structures: [(1, 1, "player_spawn")],
        ),
    ],
)]==]

local function weather_tile(x: number, y: number): SpecWeatherTileRead
    local tile = t.weather_at(x, y)
    if tile == nil then
        error(`expected weather tile readout at ({x}, {y})`)
    end
    return tile
end

local function has_falling_slot(tile: SpecWeatherTileRead, slot_name: string): boolean
    for _, slot in tile.falling do
        if slot.slot == slot_name then
            return true
        end
    end
    return false
end

local function water_liquid(x: number, y: number): number
    local liquid = t.room_liquid(x, y)
    if liquid == nil then
        error(`expected liquid reading at ({x}, {y})`)
    end
    return liquid.water or 0
end

local function water_solid(x: number, y: number): number
    local solid = t.room_solid(x, y)
    if solid == nil then
        error(`expected solid reading at ({x}, {y})`)
    end
    return solid.water or 0
end

t.world(MAP, 0, "free_build")
assert(
    t.environment().id == "warm_outdoors",
    "293.15 K map rolls warm_outdoors, got " .. t.environment().id
)
local actor = t.join()

-- Stage 1: clear starts dry with nothing falling.
assert(t.set_weather(nil, "clear") == nil, "apply clear weather")
local clear_tile = weather_tile(2, 1)
assert(#clear_tile.falling == 0, `clear weather has nothing falling, got {#clear_tile.falling}`)
assert(water_liquid(2, 1) == 0, "clear tile starts with no liquid water")
assert(water_solid(2, 1) == 0, "clear tile starts with no solid water")

-- Stage 2: rain deposits liquid water puddles and no solid water.
assert(t.set_weather(nil, "rain") == nil, "apply rain weather")
t.run_seconds(15)
local rain_tile = weather_tile(2, 1)
assert(has_falling_slot(rain_tile, "water_rain"), "water_rain is falling during rain")
assert(water_liquid(2, 1) > 0, "rain deposits liquid water on the tile")
assert(
    rain_tile.lying.liquid_depth_m > 0,
    `weather readout reports liquid puddle depth, got {rain_tile.lying.liquid_depth_m}`
)
assert(water_solid(2, 1) == 0, "warm rain deposits no solid water")

-- Stage 3: snow deposits solid water accumulation.
assert(t.set_weather(nil, "snow") == nil, "apply snow weather")
t.run_seconds(30)
local snow_tile = weather_tile(2, 1)
assert(has_falling_slot(snow_tile, "water_snow"), "water_snow is falling during snow")
assert(water_solid(2, 1) > 0, "snow deposits solid water on the tile")
assert(
    snow_tile.lying.solid_depth_m > 0,
    `weather readout reports lying snow depth, got {snow_tile.lying.solid_depth_m}`
)

-- Stage 4: switching back to warm rain melts the lying snow into puddles.
assert(t.set_weather(nil, "rain") == nil, "switch from snow back to rain")
for _ = 1, 120 do
    t.run_seconds(10)
    if water_solid(2, 1) < 1e-6 then
        break
    end
end
local solid_after_melt = water_solid(2, 1)
local liquid_after_melt = water_liquid(2, 1)
assert(
    solid_after_melt < 1e-6,
    `rain melted snow away, remaining solid {solid_after_melt} liq {liquid_after_melt} temp {t.room_temperature(2, 1)}`
)
assert(liquid_after_melt > 0, `liquid water puddles remain after melt, got {liquid_after_melt}`)

-- Stage 5: clear weather dries puddles by evaporation.
assert(t.set_weather(nil, "clear") == nil, "switch from rain to clear")
local before_dry = water_liquid(2, 1)
assert(before_dry > 0, `puddles exist before drying, got {before_dry}`)
for _ = 1, 180 do
    t.run_seconds(20)
    if water_liquid(2, 1) < 1e-6 then
        break
    end
end
local liquid_after_dry = water_liquid(2, 1)
assert(liquid_after_dry < 1e-6, `clear weather dried puddles, remaining liquid {liquid_after_dry}`)
local dried_tile = weather_tile(2, 1)
assert(#dried_tile.falling == 0, `clear weather leaves nothing falling, got {#dried_tile.falling}`)

-- Stage 6: pack staff actions toggle rain and clear on the join instance.
local rain_action = t.staff_action(actor, "lunatic/tfs:weather_rain", {})
assert(
    rain_action.ok,
    `staff weather_rain succeeded, refused={tostring(rain_action.refused)}`
)
assert(
    has_falling_slot(weather_tile(2, 1), "water_rain"),
    "staff weather_rain starts water_rain falling"
)

local clear_action = t.staff_action(actor, "lunatic/tfs:weather_clear", {})
assert(
    clear_action.ok,
    `staff weather_clear succeeded, refused={tostring(clear_action.refused)}`
)
local after_staff_clear = weather_tile(2, 1)
assert(
    #after_staff_clear.falling == 0,
    `staff weather_clear stopped falling precipitation, got {#after_staff_clear.falling}`
)
