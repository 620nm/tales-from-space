-- A wet hatch, an empty shaft and a pool below. The only pipe is on the hatch deck.
local conduit_matter = require("@helpers/conduit_matter")
local controls = require("@helpers/ui_controls")

local MAP = [==[(
    name: "intake well",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (substrate: Open)),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'l': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Light), light: Some("#FFFFFF")),
    },
    levels: [
        (
            rows: ["#########", "#########", "###...###", "###..%s#", "###...###", "#########", "#########"],
            painted: [
                (3, 2, "pool"), (4, 2, "pool"), (5, 2, "pool"),
                (3, 3, "pool"), (4, 3, "pool"), (5, 3, "pool"), (6, 3, "pool"), (7, 3, "pool"),
                (3, 4, "pool"), (4, 4, "pool"), (5, 4, "pool"),
            ],
            %s
        ),
        (rows: ["#########", "#########", "#########", "####o####", "#########", "#########", "#########"]),
        (
            rows: ["#########", "#########", "#.......#", "#......g#", "#.......#", "#########", "#########"],
            structures: [
                (4, 3, "intake", "raised", {"pipe": "west"}),
                (5, 3, "player_spawn", {"fallback": true}), %s
            ],
            painted: [(4, 3, "film")],
            conduits: [
                (x: 3, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [".........", ".........", ".........", ".........", ".........", ".........", "........."],
    blends: {
        "film": (rows: [("crude_oil", 8.0), ("o2", 26.19), ("n2", 98.53)], temperature_k: 293.15, amount: total),
        "pool": (rows: [("%s", %.3f), ("o2", 26.19), ("n2", 98.53)], temperature_k: %.2f, amount: total),
    },
)]==]

local LAMP_POWER = [==[
    structures: [(6, 3, "apn")],
    conduits: [
        (x: 5, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        (x: 6, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        (x: 6, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
        (x: 7, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
    ],
]==]

local function panel(p: number): controls.Record
    return controls.record(controls.state(p, "intake").data)
end

local function press(p: number, suffix: string, seconds: number): ()
    controls.press(p, suffix, nil, assert(t.ui_document(p, "intake")))
    t.run_seconds(seconds)
end

local function locked(p: number, action: string): ()
    local button = controls.find(p, "/act/" .. action, assert(t.ui_document(p, "intake")))
    assert(button == nil or button.disabled == true, action .. " must be locked")
end

local function well(powered: boolean, liters: number, lit: boolean, slurry: boolean): number
    local map = MAP:format(
        if lit then "l.g" else "...",
        if lit then LAMP_POWER else "",
        if powered then '(6, 3, "apn"),' else "",
        if slurry then "tholin_slurry" else "water",
        if slurry then liters * 1050 / 239.41 else liters * 55.51,
        if slurry then 200 else 293.15
    )
    t.world(map, 0)
    local p = t.join()
    t.run_seconds(2.5)
    t.click(p, 4, 3, assert(t.target_at(p, 4, 3, "intake")))
    t.run_seconds(0.6)
    assert(panel(p).powered == powered, "the winch works with or without mains")
    locked(p, "start")
    press(p, "/act/bottom", 3.2)
    local head = panel(p)
    assert(head.level == 0 and head.travel == "idle" and head.on == false)
    return p
end

local function water(x: number, y: number, level: number): number
    local pool = t.room_liquid(x, y, level)
    return (pool and pool.water) or 0
end

local function slurry(x: number, y: number): number
    return assert(t.room_liquid(x, y, 0)).tholin_slurry or 0
end

local function delivered(): number
    local pipe = assert(conduit_matter.liquid(3, 3, "l3", 2))
    assert(not pipe.crude_oil, "no draw from the hatch")
    return pipe.tholin_slurry or 0
end

local function nitrogen(): number
    local total = 0
    for x = 3, 7 do
        for y = 2, 4 do
            local gas = t.room_gas(x, y, 0)
            total += (gas and gas.n2) or 0
        end
    end
    local shaft = t.room_gas(4, 3, 1)
    return total + ((shaft and shaft.n2) or 0)
end

-- Each 2 L film stays put, so a missing or extra tile cannot hide in runoff.
for _, service in { 1, 5, 9 } do
    local p = well(true, 2, false, true)
    press(p, "/service/" .. service, 0.6)
    local settings = panel(p)
    assert(settings.service == service and settings.rate_lps == 10)
    assert(slurry(4, 3) > 1.99, "lowering the head draws nothing")
    local before, gas = delivered(), nitrogen()
    press(p, "/act/start", 1.5)
    assert(panel(p).on == true)
    locked(p, "raise")
    locked(p, "stow")
    local collected = delivered() - before
    assert(math.abs(collected - 2 * service) < 0.02, `the upper L3 line takes {collected} L at reach {service}`)
    assert(math.abs(nitrogen() - gas) < 0.05, "the lower room keeps its gas")
    assert(math.abs(assert(t.room_liquid(4, 3, 2)).crude_oil - 2) < 1e-6, "the hatch stays wet")
    for x = 3, 5 do
        for y = 2, 4 do
            local distance = math.abs(x - 4) + math.abs(y - 3)
            local drained = distance == 0 or service == 9 or (service == 5 and distance == 1)
            local left = slurry(x, y)
            assert(
                if drained then left < 1e-6 else left > 1.99,
                `reach {service}: ({x},{y}) {left} L`
            )
        end
    end
    assert(slurry(6, 3) > 1.99, "outside the ring")
    assert(#t.script_errors() == 0)
end

local function pool_liters(): number
    local total = water(6, 3, 0) + water(7, 3, 0)
    for x = 3, 5 do
        for y = 2, 4 do
            total += water(x, y, 0)
        end
    end
    return total
end

local function sonar(p: number): ()
    local view = panel(p)
    assert(view.camera == nil, "no optical feed under opaque or unlit liquid")
    local echo = controls.text(view.sonar)
    assert(#echo == 121)
    assert(echo:sub(60, 62) == "...", "open pool along the head row")
    assert(echo:sub(59, 59) == "#", "pool wall two tiles west")
end

-- The same lit pool switches from optical to sonar in opaque slurry.
local lit = well(true, 600, true, false)
assert(panel(lit).camera ~= nil and panel(lit).sonar == nil)
local opaque = well(true, 600, true, true)
assert((assert(t.room_liquid(4, 3, 0)).tholin_slurry or 0) > 250)
sonar(opaque)

local dark = well(true, 600, false, false)
sonar(dark)
if panel(dark).service ~= 1 then
    press(dark, "/service/1", 0.6)
end
press(dark, "/act/start", 0.6)
local full = pool_liters()
local function pumped_water(): number
    return assert(conduit_matter.liquid(3, 3, "l3", 2)).water or 0
end
local wet = pumped_water()
t.run_seconds(1)
local drawn = full - pool_liters()
assert(math.abs(pumped_water() - wet - 10) < 0.1, "ordinary water reaches the upper pipe")
assert(math.abs(drawn - 10) < 0.1, `stock draw over one second: {drawn} L`)
press(dark, "/act/shutdown", 0.6)
assert(panel(dark).on == false)
local stopped = pool_liters()
t.run_seconds(1)
assert(math.abs(pool_liters() - stopped) < 0.1, "switching off stops a wet head")
press(dark, "/act/stow", 0.6)
assert(panel(dark).travel == "up")
locked(dark, "start")
t.run_seconds(2.6)
assert(panel(dark).depth == 0 and math.abs(pool_liters() - stopped) < 0.1)
assert(#t.script_errors() == 0)

local unpowered = well(false, 2, false, true)
locked(unpowered, "start")
t.run_seconds(1)
assert(slurry(4, 3) > 1.99 and delivered() == 0, "hand power only moves the winch")
assert(#t.script_errors() == 0)
