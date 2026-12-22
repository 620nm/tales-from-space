local gas_stages = t.content_module("power/gas_turbine_stages") :: any
local steam_stages = t.content_module("power/steam_turbine_stages") :: any
local turbine_layers = t.content_module("power/turbine_layers") :: any
local turbine_parts = t.content_module("power/turbine_parts") :: any

-- What a reading of a turbine line lights, reading by reading
-- (docs/power/gas-turbine.md, "Lamps, gauge and rotor"). The states no world
-- reaches in seconds, a rotor near destruction above all, are here;
-- turbine_look_test.luau runs real lines.

local GREEN, YELLOW, RED, NETWORK = "#50ff31", "#ffd60e", "#ff441b", "#00ccff"
-- A `turbine_layers.LineReading`.
type Reading = { [string]: any }
local MAX_RPM = turbine_parts.max_rpm(1)

-- A sound, powered line standing still with nothing wrong.
local function line(changes: { [string]: any }): Reading
    local reading: Reading = {
        networked = false,
        unlocked = false,
        inlet_kpa = 500,
        outlet_kpa = 0,
        inlet_rpm = 600,
        heat = "nominal",
        power_w = 0,
        cable = "live",
    }
    for key, value in changes do
        reading[key] = if value == "blocked" then nil else value
    end
    return reading
end

-- The core's look facing east, its terminal south: the screen's color, then
-- each lit lamp as "number color" with "blink" where it blinks.
local function look(reading: Reading?): string
    local stack = turbine_layers.core_stack("east", reading)
    local colors: { [string]: string } = {}
    for _, row in stack.colors do
        colors[row.layer] = row.color
    end
    local said: { string } = {}
    for _, layer in stack.layers do
        local screen = string.match(layer, "^turbine_core_screen_(%a+)_s$")
        local lamp, blink = string.match(layer, "^turbine_core_led_(%d)(_?%a*)_s$")
        if screen ~= nil then
            said[#said + 1] = screen
        else
            assert(lamp ~= nil, "a layer of the south terminal: " .. layer)
            said[#said + 1] = lamp .. (if blink == "_blink" then "blink" else "") .. colors[layer]
        end
    end
    return table.concat(said, " ")
end

local CASES: { { name: string, reading: Reading?, want: string } } = {
    { name = "no whole line", reading = nil, want = "" },
    { name = "no cable", reading = line({ cable = "none", networked = true }), want = "" },
    {
        name = "a dead cable",
        reading = line({ cable = "dead", networked = true, inlet_kpa = "blocked" }),
        want = "",
    },
    { name = "standing still", reading = line({}), want = "yellow" },
    { name = "a covered cable", reading = line({ cable = "hidden" }), want = "yellow" },
    { name = "networked", reading = line({ networked = true }), want = "yellow 1" .. NETWORK },
    { name = "unlocked", reading = line({ unlocked = true }), want = "yellow 2" .. GREEN },
    { name = "thin inlet", reading = line({ inlet_rpm = 0.9 }), want = "yellow 3" .. YELLOW },
    {
        name = "outlet above inlet, before thin inlet",
        reading = line({ outlet_kpa = 502, inlet_rpm = 0 }),
        want = "yellow 3" .. RED,
    },
    {
        name = "blocked inlet",
        reading = line({ inlet_kpa = "blocked", inlet_rpm = 0 }),
        want = "yellow 3blink" .. RED,
    },
    {
        name = "blocked outlet",
        reading = line({ outlet_kpa = "blocked" }),
        want = "yellow 3blink" .. RED,
    },
    { name = "recovering", reading = line({ heat = "recovering" }), want = "yellow 4" .. GREEN },
    { name = "near its limit", reading = line({ heat = "near_limit" }), want = "yellow 4" .. YELLOW },
    { name = "generating", reading = line({ power_w = 9 }), want = "green 5" .. GREEN },
    {
        name = "generating too little",
        reading = line({ power_w = 9, cable = "dead" }),
        want = "yellow 5" .. YELLOW,
    },
    {
        name = "damaging beats generating",
        reading = line({ power_w = 9, heat = "damaging" }),
        want = "red 4" .. RED .. " 5" .. GREEN,
    },
    {
        name = "near destruction",
        reading = line({ power_w = 9, heat = "near_destruction" }),
        want = "red 4blink" .. RED .. " 5" .. GREEN,
    },
}
for _, case in CASES do
    local got = look(case.reading)
    assert(got == case.want, case.name .. ": wanted [" .. case.want .. "], got [" .. got .. "]")
end

-- The rotor: still at rest, slow under 5%, medium under half, then fast.
local SPEEDS: { { rpm: number, want: string } } = {
    { rpm = 0, want = "still" },
    { rpm = 1, want = "slow" },
    { rpm = 2499, want = "slow" },
    { rpm = 2500, want = "medium" },
    { rpm = 24999, want = "medium" },
    { rpm = 25000, want = "fast" },
}
for _, case in SPEEDS do
    local got = turbine_layers.rotor_speed(case.rpm, MAX_RPM)
    assert(got == case.want, case.rpm .. " rpm turns " .. case.want .. ", got " .. got)
end

-- The needle: far left under one rpm, its first notch at one, even steps,
-- far right at 5% of the rating and past it.
local NEEDLES: { { rpm: number, want: number } } = {
    { rpm = 0, want = 1 },
    { rpm = 0.99, want = 1 },
    { rpm = 1, want = 2 },
    { rpm = 499, want = 2 },
    { rpm = 502, want = 3 },
    { rpm = 1251, want = 4 },
    { rpm = 2499, want = 6 },
    { rpm = 2500, want = 7 },
    { rpm = 60000, want = 7 },
}
for _, case in NEEDLES do
    local got = turbine_layers.needle_frame(case.rpm, MAX_RPM)
    assert(got == case.want, case.rpm .. " rpm is picture " .. case.want .. ", got " .. got)
end

-- What tier-one parts make of a pressure, ends of the gauge for each family.
local function gas_rpm(kpa: number): number
    return gas_stages.pressure_rpm(kpa, 0.25, 0.25, 0.85)
end
local function steam_rpm(kpa: number): number
    return steam_stages.pressure_rpm(kpa, 0.25, 0.25, 0.85, 2)
end
local GAUGES: { [string]: (kpa: number) -> number } = { gas = gas_rpm, steam = steam_rpm }
for name, rpm in GAUGES do
    assert(rpm(0) == 0, name .. ": a vacuum turns nothing")
    assert(rpm(0.1) < 1, name .. ": a wisp is under one rpm")
    assert(rpm(101) > 1 and rpm(101) < 2500, name .. ": one atmosphere is mid-scale")
    assert(rpm(5000) > 2500, name .. ": 5 MPa is off the right end")
end

-- Heat damage reddens the rotor; a sound one keeps the art's gray.
assert(#turbine_layers.rotor_stack("east", "still", 0).colors == 0, "a sound rotor is not tinted")
assert(
    turbine_layers.rotor_stack("east", "fast", 1).colors[1].color == "#ff281c",
    "a rotor at the end of its life is red"
)
