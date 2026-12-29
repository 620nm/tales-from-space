-- Temperate diurnal weather cycle (`day_cycles/temperate_day.luau`) on open
-- outdoor ground (`warm_outdoors`): midnight cools air below 290 K and dims
-- sky light under `dark_light_floor` (0.08), hiding unlit distant items past
-- `dark_sight_radius` (2) while keeping near items and lamp-lit distant items
-- visible; noon warms air above 296 K and brightens the sky (> 0.6) so distant
-- unlit items reappear; the following midnight cools and darkens them again.
local MAP = [==[(
    name: "day night outdoors",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        'o': (composition: ()),
        'l': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Light), light: Some("#FFFFFF")),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'O': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "ooooooooooooo",
                "ooooooooooolo",
                "oooooooooooao",
                "oooooooooooOg",
            ],
            structures: [(11, 2, "apn"), (6, 1, "player_spawn")],
            items: [(1, 1, "crowbar"), (4, 1, "crowbar"), (11, 1, "wrench")],
            conduits: [
                (x: 11, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 11, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 12, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==]

local function drawn_item(viewer: number, x: number, y: number, item_name: string): boolean
    for _, name in t.drawn_at(viewer, x, y) do
        if name == item_name then
            return true
        end
    end
    return false
end

local function room_temp(x: number, y: number): number
    local kelvin = t.room_temperature(x, y)
    if kelvin == nil then
        error(`expected air temperature at ({x}, {y})`)
    end
    return kelvin
end

local function sky_light_at(viewer: number, x: number, y: number): { number }
    local rgb = t.received_light(viewer, x, y, 0)
    if rgb == nil then
        error(`expected received sky light at ({x}, {y}, 0)`)
    end
    return rgb
end

local function max_channel(rgb: { number }): number
    local peak = rgb[1]
    if rgb[2] > peak then
        peak = rgb[2]
    end
    if rgb[3] > peak then
        peak = rgb[3]
    end
    return peak
end

t.world(MAP, 0, "free_build")
assert(
    t.environment().id == "warm_outdoors",
    "293.15 K map rolls warm_outdoors, got " .. t.environment().id
)
local viewer = t.join()

local midnight_weather: { [string]: unknown } = {
    sky_light = { color = "#FFF8E8", intensity = 1.0 },
    insolation = 600.0,
    day_cycle = "temperate_day",
    day_phase = 0.0,
}
assert(t.set_weather(nil, midnight_weather) == nil, "attach temperate_day at midnight")
t.run_seconds(3)

-- Midnight: cold sky, dim outdoor light, darkness sight active, east lamp lit.
local read = t.weather_read()
if read == nil then
    error("expected live weather read after attaching day cycle")
end
local cycle = read.day_cycle
assert(cycle ~= nil and cycle.id == "temperate_day", "temperate_day day cycle is active")

local lamp = t.light_at(11, 1)
assert(lamp ~= nil and lamp.enabled and lamp.emits, "east pad ceiling lamp is powered and lit")

local midnight_temp_k = room_temp(1, 1)
assert(midnight_temp_k < 290.0, `midnight outdoor air cooled below 290 K, got {midnight_temp_k}`)

local midnight_peak = max_channel(sky_light_at(viewer, 6, 1))
assert(midnight_peak < 0.08, `midnight sky light is dim (< 0.08), got {midnight_peak}`)

assert(
    drawn_item(viewer, 4, 1, "crowbar"),
    "near crowbar within dark_sight_radius stays visible at midnight"
)
assert(
    not drawn_item(viewer, 1, 1, "crowbar"),
    "unlit distant crowbar is hidden in midnight darkness"
)
assert(
    drawn_item(viewer, 11, 1, "wrench"),
    "lamp-lit distant wrench remains visible at midnight"
)

-- Advance half a cycle (300 s) to noon (phase ~= 0.5).
t.run_seconds(300)

local noon_temp_k = room_temp(1, 1)
assert(noon_temp_k > 296.0, `noon outdoor air warmed above 296 K, got {noon_temp_k}`)
assert(
    noon_temp_k - midnight_temp_k >= 10.0,
    `noon air is at least 10 K warmer than midnight ({midnight_temp_k} -> {noon_temp_k})`
)

local noon_rgb = sky_light_at(viewer, 6, 1)
assert(
    noon_rgb[1] > 0.6 and noon_rgb[2] > 0.6 and noon_rgb[3] > 0.6,
    `noon sky light is bright (> 0.6 on all channels), got ({noon_rgb[1]}, {noon_rgb[2]}, {noon_rgb[3]})`
)
assert(
    drawn_item(viewer, 1, 1, "crowbar"),
    "unlit distant crowbar becomes visible under noon daylight"
)

-- Advance the second half cycle (300 s) back to midnight.
t.run_seconds(300)

local next_midnight_temp_k = room_temp(1, 1)
assert(
    next_midnight_temp_k < 290.0,
    `second midnight air cooled back below 290 K, got {next_midnight_temp_k}`
)

local next_midnight_peak = max_channel(sky_light_at(viewer, 6, 1))
assert(
    next_midnight_peak < 0.08,
    `second midnight sky light dimmed again (< 0.08), got {next_midnight_peak}`
)
assert(
    not drawn_item(viewer, 1, 1, "crowbar"),
    "unlit distant crowbar disappears again at the next midnight"
)
