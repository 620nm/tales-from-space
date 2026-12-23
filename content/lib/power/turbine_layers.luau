local turbine = require("@lib/power/turbine")

-- What a turbine's lamps, screen, gauge and rotor say: which layers each
-- section may wear (assets/sprites/63-steam-turbine.ron) and which it wears for
-- a given reading. Nothing here reads the world; lib/power/turbine_look.luau
-- does, and puts the layers on.
local turbine_layers = {}

-- A stack of layers, bottom first, and the colors some of them take.
export type LayerStack = { layers: { string }, colors: { AppearanceLayerColor } }

export type RotorSpeed = "still" | "slow" | "medium" | "fast"

-- What heat is doing to the rotor.
export type HeatState = "nominal" | "recovering" | "near_limit" | "damaging" | "near_destruction"

-- One look at a whole line. A pressure is nil where the tile is blocked.
export type LineReading = {
    networked: boolean,
    unlocked: boolean,
    inlet_kpa: number?,
    outlet_kpa: number?,
    -- The shaft speed the inlet's pressure could make.
    inlet_rpm: number,
    heat: HeatState,
    power_w: number,
    -- The network the core feeds; nil with no cable under it.
    bus: FlowBus?,
    -- Its generation has fallen short of demand within the last looks.
    short: boolean,
}

type LampColor = "green" | "yellow" | "red" | "network"
type Lamp = { color: LampColor, blinking: boolean }

-- The share of the line's rated speed the gauge ends at and the slow rotor
-- stops at, 2500 rpm on tier-one parts. The one place that limit is set.
turbine_layers.SLOW_SHARE = 0.05
-- The share a medium rotor stops at.
local MEDIUM_SHARE = 0.5

-- The gauge: the first picture is far left, the rest run from one rpm to
-- the slow limit.
local NEEDLE_FRAMES = 7
-- How far the outlet's pressure must pass the inlet's to count as higher,
-- kPa, so two tiles of one room do not flicker the lamp.
local HIGHER_KPA = 1
-- How far generation and demand must part to count as unequal, a share of
-- the generation, so the lamp does not flicker where they meet.
local BALANCE_SHARE = 0.02
-- Watts taken from the network that count as feeding somebody.
local FEEDING_W = 1
-- Seven reddening steps, so a rotor slowly wearing is not painted each pass.
local TINT_STEPS = 7
-- The rotor's color at full damage; white leaves the art its cold gray.
local HOT_RED, HOT_GREEN, HOT_BLUE = 0xff, 0x28, 0x1c

-- `network` is the access point's connected lamp.
local LAMP_COLORS: { [LampColor]: string } = {
    green = "#50ff31",
    yellow = "#ffd60e",
    red = "#ff441b",
    network = "#00ccff",
}
local LAMPS = 5
-- The lamps with a blinking picture: pressure, heat and power.
local BLINKING_LAMPS = table.freeze({ 3, 4, 5 })
local SCREEN_COLORS = table.freeze({ "green", "yellow", "red" })
local ROTOR_SPEEDS: { RotorSpeed } = { "still", "slow", "medium", "fast" }

local INLET = "turbine_inlet_needle_"
local SCREEN = "turbine_core_screen_"
local LED = "turbine_core_led_"
local BLINK = "_blink"
local ROTOR = "turbine_exhaust_rotor_"

local ROTOR_TINTS: { string } = {}
for step = 1, TINT_STEPS do
    local share = step / TINT_STEPS
    ROTOR_TINTS[step] = string.format(
        "#%02x%02x%02x",
        (255 + (HOT_RED - 255) * share + 0.5) // 1,
        (255 + (HOT_GREEN - 255) * share + 0.5) // 1,
        (255 + (HOT_BLUE - 255) * share + 0.5) // 1
    )
end
table.freeze(ROTOR_TINTS)

-- `name` once for each way a section can stand.
local function add_facings(names: { string }, art: turbine.SectionArt, name: string): ()
    for _, facing in turbine.FACINGS do
        names[#names + 1] = name .. "_" .. turbine.art_suffix(art, facing)
    end
end

-- Every layer an inlet may wear, for its prototype to declare.
function turbine_layers.inlet(): { string }
    local names: { string } = {}
    for frame = 1, NEEDLE_FRAMES do
        add_facings(names, "inlet", INLET .. frame)
    end
    return names
end

-- Every layer a core may wear.
function turbine_layers.core(): { string }
    local names: { string } = {}
    for _, color in SCREEN_COLORS do
        add_facings(names, "core", SCREEN .. color)
    end
    for lamp = 1, LAMPS do
        add_facings(names, "core", LED .. lamp)
    end
    for _, lamp in BLINKING_LAMPS do
        add_facings(names, "core", LED .. lamp .. BLINK)
    end
    return names
end

-- Every layer an exhaust may wear.
function turbine_layers.exhaust(): { string }
    local names: { string } = {}
    for _, speed in ROTOR_SPEEDS do
        add_facings(names, "exhaust", ROTOR .. speed)
    end
    return names
end

-- How fast the rotor looks at `rpm` on parts rated for `max_rpm`.
function turbine_layers.rotor_speed(rpm: number, max_rpm: number): RotorSpeed
    if rpm <= 0 then
        return "still"
    elseif rpm < turbine_layers.SLOW_SHARE * max_rpm then
        return "slow"
    elseif rpm < MEDIUM_SHARE * max_rpm then
        return "medium"
    end
    return "fast"
end

-- Which needle picture shows a pressure good for `inlet_rpm`: 1 below one
-- rpm, 2 at one, then evenly up to 7 at the slow limit and past it.
function turbine_layers.needle_frame(inlet_rpm: number, max_rpm: number): number
    if inlet_rpm < 1 then
        return 1
    end
    local limit = turbine_layers.SLOW_SHARE * max_rpm
    if inlet_rpm >= limit then
        return NEEDLE_FRAMES
    end
    return 2 + (inlet_rpm - 1) / (limit - 1) * (NEEDLE_FRAMES - 2) // 1
end

function turbine_layers.inlet_stack(facing: string, frame: number): LayerStack
    return {
        layers = { INLET .. frame .. "_" .. turbine.art_suffix("inlet", facing) },
        colors = {},
    }
end

-- The rotor at `speed`, reddened by `damage`, 0 sound to 1 destroyed.
function turbine_layers.rotor_stack(facing: string, speed: RotorSpeed, damage: number): LayerStack
    local layer = ROTOR .. speed .. "_" .. turbine.art_suffix("exhaust", facing)
    local step = (damage * TINT_STEPS + 0.5) // 1
    if step <= 0 then
        return { layers = { layer }, colors = {} }
    end
    local color = ROTOR_TINTS[if step < TINT_STEPS then step else TINT_STEPS]
    return { layers = { layer }, colors = { { layer = layer, color = color } } }
end

local function lamp(color: LampColor, blinking: boolean): Lamp
    return { color = color, blinking = blinking }
end

-- The third lamp, worst first.
local function pressure_lamp(line: LineReading): Lamp?
    local inlet_kpa, outlet_kpa = line.inlet_kpa, line.outlet_kpa
    if inlet_kpa == nil or outlet_kpa == nil then
        return lamp("red", true)
    elseif outlet_kpa > inlet_kpa + HIGHER_KPA then
        return lamp("red", false)
    elseif line.inlet_rpm < 1 then
        return lamp("yellow", false)
    end
    return nil
end

-- The fourth lamp.
local function heat_lamp(heat: HeatState): Lamp?
    if heat == "near_destruction" then
        return lamp("red", true)
    elseif heat == "damaging" then
        return lamp("red", false)
    elseif heat == "near_limit" then
        return lamp("yellow", false)
    elseif heat == "recovering" then
        return lamp("green", false)
    end
    return nil
end

-- Whether a network's loads want more than its generators make. A battery
-- making up the difference does not count: the generation still falls short.
function turbine_layers.falls_short(bus: FlowBus?): boolean
    return bus ~= nil and bus.demand_w > bus.supply_w * (1 + BALANCE_SHARE) + FEEDING_W
end

-- The fifth lamp. A battery taking charge uses what the loads leave, so the
-- lamp is steady until the batteries are full too, and only then blinks.
local function power_lamp(line: LineReading): Lamp?
    local bus = line.bus
    if line.power_w <= 0 or bus == nil then
        return nil
    elseif line.short then
        return lamp("yellow", false)
    elseif bus.demand_w <= FEEDING_W and bus.supply_w - bus.spare_w <= FEEDING_W then
        return nil
    end
    return lamp("green", bus.spare_w > bus.supply_w * BALANCE_SHARE)
end

-- Whether the core's lamps have anything to run on: its own output or a live
-- network.
local function powered(line: LineReading): boolean
    return line.power_w > 0 or (line.bus ~= nil and line.bus.live)
end

-- The core's screen and lamps; nothing at all for no line or no power.
function turbine_layers.core_stack(facing: string, line: LineReading?): LayerStack
    local layers: { string } = {}
    local colors: { AppearanceLayerColor } = {}
    if line == nil or not powered(line) then
        return { layers = layers, colors = colors }
    end
    local suffix = "_" .. turbine.art_suffix("core", facing)
    local pressure, power = pressure_lamp(line), power_lamp(line)
    local screen = "yellow"
    if line.heat == "damaging" or line.heat == "near_destruction" then
        screen = "red"
    elseif pressure == nil and power ~= nil and power.color == "green" then
        screen = "green"
    end
    layers[1] = SCREEN .. screen .. suffix
    local lamps: { [number]: Lamp? } = {
        [1] = if line.networked then lamp("network", false) else nil,
        [2] = if line.unlocked then lamp("green", false) else nil,
        [3] = pressure,
        [4] = heat_lamp(line.heat),
        [5] = power,
    }
    for index = 1, LAMPS do
        local lit = lamps[index]
        if lit ~= nil then
            local layer = LED .. index .. (if lit.blinking then BLINK else "") .. suffix
            layers[#layers + 1] = layer
            colors[#colors + 1] = { layer = layer, color = LAMP_COLORS[lit.color] }
        end
    end
    return { layers = layers, colors = colors }
end

return turbine_layers
