local conduit_matter = require("@helpers/conduit_matter")
local dock = require("@helpers/dock")
local ui_controls = require("@helpers/ui_controls")

-- The evaporator (lib/process/evaporator.luau): liquid in from the inlet or a
-- docked vessel, gas alone out of the outlet, nothing back from either, and a
-- picture for each condition.

local PREFIX = "evaporator_"

-- One pipe length in a map's conduit list, with an optional blend.
local function pipe(x: number, y: number, blend: string?): string
    local fill = if blend ~= nil then ', blend: Some("' .. blend .. '")' else ""
    return `(x: {x}, y: {y}, conduit: "pipe", channel: "l3", kind: "standard", facing: 15{fill}),`
end

-- A room of three rows by seven, wired throughout; `powered` stands a
-- generator and its APN in the bottom row.
local function room(pipes: { string }, structures: string, items: string, powered: boolean): string
    local conduits = table.clone(pipes)
    if powered then
        for y = 1, 3 do
            for x = 1, 7 do
                for _, channel in { "l1", "l2" } do
                    conduits[#conduits + 1] =
                        `(x: {x}, y: {y}, conduit: "power", channel: "{channel}", kind: "cable", facing: 15),`
                end
            end
        end
    end
    return [==[(
    name: "evaporator bench",
    blends: {
        "feed": (rows: [("water:liquid", 75.0)], temperature_k: 293.15, amount: per_m3),
        "outlet_gas": (rows: [("co2:gas", 285.0)], temperature_k: 293.15, amount: per_m3),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#.......#",
                "]==] .. (if powered then "#....g..#" else "#.......#") .. [==[",
                "#########",
            ],
            items: []==] .. items .. [==[],
            conduits: []==] .. table.concat(conduits, "\n") .. [==[],
            structures: []==]
        .. structures
        .. (if powered then '(4, 3, "apn"),' else "")
        .. [==[],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==]
end

local function pipe_of(x: number, y: number, which: string): number
    local held = conduit_matter.gas(x, y)
    return held and held[which] or 0.0
end

-- Moles of `key` in a vessel or in a machine's jar, every phase.
local function held_in(handle: SpecObservedTarget, key: string): number
    local reading = assert(t.vessel(handle), "that holds matter")
    local entry = reading.contents[key]
    return if entry ~= nil then (entry.solid or 0) + (entry.liquid or 0) + (entry.gas or 0) else 0
end

-- The layers the evaporator at `x` wears, without the family name.
local function wears(x: number): string
    local names: { string } = {}
    for _, layer in assert(t.structure_at(x, 1)).overlays do
        names[#names + 1] = string.gsub(layer, PREFIX, "")
    end
    return table.concat(names, " ")
end

local function expect(x: number, state: string, sprite: string, layers: string, why: string)
    local machine = assert(t.structure_at(x, 1), why)
    assert(machine.state == state, why .. ": state " .. tostring(machine.state))
    assert(machine.sprite == sprite, why .. ": sprite " .. tostring(machine.sprite))
    assert(wears(x) == layers, why .. ": wears " .. wears(x))
end

local function draws(p: number, x: number, sprite: string): boolean
    local target = assert(t.target_at(p, x, 1, "evaporator"))
    return table.find(t.layers(p, target), sprite) ~= nil
end

-- The color a player sees on one of the layers of the evaporator at `x`.
local function tint(p: number, x: number, sprite: string): string?
    for _, layer in t.seen(p, assert(t.target_at(p, x, 1, "evaporator"))).layers do
        if layer.sprite == sprite then
            return if layer.color ~= nil then string.upper(layer.color) else nil
        end
    end
    return nil
end

local function says(p: number, x: number, line: string): boolean
    local target = assert(t.target_at(p, x, 1, "evaporator"))
    local look = assert(t.examine(p, x, 1, target), "an evaporator answers examine")
    return table.find(look.lines, line) ~= nil
end

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

-- ---------------------------------------------------------------
-- 1. A BEAKER AND A WET INLET, WITH THE OUTLET EAST
-- ---------------------------------------------------------------
t.world(
    room(
        { pipe(1, 1, "feed"), pipe(2, 1, "feed"), pipe(4, 1), pipe(5, 1) },
        '(3, 2, "player_spawn"), (3, 1, "evaporator"),',
        '(2, 2, "beaker.ethanol"), (4, 2, "screwdriver"),',
        true
    ),
    7
)
local p = t.join()
t.run_seconds(1.5)
local machine = assert(t.target_at(p, 3, 1, "evaporator"))

expect(3, "standby", "evaporator", "led_ready flange_west flange_east", "powered and switched off")
assert(draws(p, 3, "evaporator_flange_west"), "a nut over the tiles where the inlet pipe joins")
assert(draws(p, 3, "evaporator_flange_east"), "and where the outlet pipe does")
assert(
    says(p, 3, "Its inlet is on the west side and its gas outlet on the east."),
    "examine tells the inlet from the outlet"
)

-- A docked beaker shows in the open bay, then in the jar.
local booze = assert(t.target_at(p, 2, 2, "beaker.ethanol"))
assert(t.charge(booze, "salt", 0.01, { phase = "solid", temperature = 293.15 }), "a pinch of salt")
local charged = held_in(booze, "ethanol")
assert(charged > 0.5, "with what it shipped with: " .. charged)
t.click(p, 2, 2, booze)
t.run_ticks(2)
t.click(p, 3, 1, machine)
t.run_ticks(3)
assert(t.hands(p).held == nil, "the beaker is in the machine")
assert(#dock.rows("beaker") > 0, "and the dock is on the record")
expect(3, "open_beaker", "evaporator_open_beaker", "beaker_fill led_ready flange_west flange_east", "the bay with the beaker in it")
t.run_seconds(2.5)
local spirit = tint(p, 3, "evaporator_liquid")
assert(spirit ~= nil and spirit ~= "#65D4FF", "ethanol keeps its own color")
expect(3, "standby", "evaporator", "liquid led_ready flange_west flange_east", "loaded")

-- Switched off, nothing moves in or out.
t.run_seconds(5)
assert(held_in(machine, "water") == 0, "a machine switched off takes no feed")
assert(held_in(machine, "ethanol") == 0, "and pours nothing out of the beaker")
assert(pipe_of(4, 1, "ethanol") == 0, "so nothing reaches the outlet")

t.click(p, 3, 1, machine)
t.run_ticks(2)
local ui = ui_controls.record(assert(t.ui(p)))
assert(
    ui_controls.live_value(ui, "dock.vessel") == "beaker (ethanol)",
    "the panel names what is in it"
)
assert(type(ui_controls.live_value(ui, "in_kpa")) == "number", "reads the inlet")
assert(type(ui_controls.live_value(ui, "out_kpa")) == "number", "and the outlet")
local data = ui_controls.record(assert(ui.data, "missing script data"))
assert(ui_controls.live_value(ui, "inverted") == false and data.status == "standby", "and which is which")
local dial = ui_controls.record(assert(data.target_k, "missing target_k dial"))
near(ui_controls.number(dial.value), 450, 1e-9, "its dial opens above water's boil")

local ethanol_before = assert(t.matter_totals().substances.ethanol)
ui_controls.toggle(p, "on")
t.run_seconds(1.5)
expect(3, "working", "evaporator", "boil bubbles heater led_working flange_west flange_east", "heating a wet jar")
assert(tint(p, 3, "evaporator_boil") == "#65D4FF", "mostly water reads as water")
t.run_seconds(1)
local element = assert(t.light_at(3, 1))
assert(element.emits and element.watts == 10000, "the lit element glows and draws its full load")
assert(held_in(machine, "water") > 1.0, "the inlet fed the jar")
assert(held_in(machine, "ethanol") > 0.4, "and so did the beaker")

t.run_seconds(60)
assert(pipe_of(4, 1, "ethanol") > 1e-3, "a minute and nothing left by the outlet")
assert(pipe_of(4, 1, "water") > 1e-3, "nor any steam off the inlet's water")
near(held_in(machine, "salt"), 0.01, 1e-6, "what does not boil stays in the jar")
assert(pipe_of(1, 1, "ethanol") == 0, "and nothing goes back up the inlet")
near(
    assert(t.matter_totals().substances.ethanol),
    ethanol_before,
    1e-6,
    "every mole of it is still on the books"
)

-- Ejecting hands back the vessel with
-- what the jar still held, residue and all.
ui_controls.toggle(p, "on")
t.run_seconds(1.5)
assert(assert(t.structure_at(3, 1)).state == "standby", "switched off")
assert(not assert(t.light_at(3, 1)).enabled, "and dark")
ui_controls.toggle(p, "eject")
t.run_ticks(3)
assert(t.hands(p).held == "beaker.ethanol", "the eject button hands it back")
assert(#dock.undocked_rows("beaker") > 0, "and the undock is on the record too")
assert(assert(t.structure_at(3, 1)).state == "open_empty", "out of an open, empty bay")
assert(held_in(booze, "salt") > 0, "with salt left from the batch")
t.run_seconds(2.5)
t.drop(p)
t.run_ticks(2)

-- The panel comes off a machine that is switched off, and takes every layer.
t.click(p, 4, 2, assert(t.target_at(p, 4, 2, "screwdriver")))
t.run_ticks(2)
t.click(p, 3, 1, machine)
t.run_ticks(3)
expect(3, "open", "evaporator_open", "flange_west flange_east", "the maintenance panel off")
t.run_seconds(1.5)
expect(3, "open", "evaporator_open", "flange_west flange_east", "and it stays off")

-- ---------------------------------------------------------------
-- 2. REVERSED, AGAINST A FULL OUTLET, THEN SWAPPED BACK
-- ---------------------------------------------------------------
t.world(
    room(
        { pipe(1, 1, "outlet_gas"), pipe(3, 1), pipe(5, 1, "feed") },
        '(3, 2, "player_spawn"), (2, 1, "evaporator", { "inverted": true }), (4, 1, "evaporator", { "inverted": true }),',
        "",
        true
    ),
    7
)
local w = t.join()
t.run_seconds(1.5)
assert(
    says(w, 2, "Its inlet is on the east side and its gas outlet on the west."),
    "a machine placed reversed swaps its ports"
)
for _, x in { 2, 4 } do
    t.click(w, x, 1, assert(t.target_at(w, x, 1, "evaporator")))
    t.run_ticks(2)
    ui_controls.toggle(w, "on")
    t.run_seconds(1.5)
end
expect(2, "working", "evaporator", "led_working flange_west flange_east", "a dry jar is hot at once, and its element rests")
t.run_seconds(15)
local outlet = pipe_of(1, 1, "co2")
assert(outlet > 1.0, "the outlet run holds its gas: " .. outlet)
assert(held_in(assert(t.target_at(w, 2, 1, "evaporator")), "co2") == 0, "none of it enters the jar")
assert(pipe_of(3, 1, "co2") == 0, "or the inlet")

-- The second machine is reversed too: it feeds from the east.
assert(held_in(assert(t.target_at(w, 4, 1, "evaporator")), "water") > 1.0, "a reversed inlet feeds the jar")

-- Swapped from its panel, the first machine takes the gas it held back.
t.click(w, 2, 1, assert(t.target_at(w, 2, 1, "evaporator")))
t.run_ticks(2)
ui_controls.script_action(w, "reverse_flow")
t.run_ticks(2)
assert(
    ui_controls.live_value(ui_controls.record(assert(t.ui(w))), "inverted") == false,
    "the panel shows the swap"
)
assert(
    says(w, 2, "Its inlet is on the west side and its gas outlet on the east."),
    "and so does an examine"
)
t.run_seconds(15)
assert(pipe_of(3, 1, "co2") > 1e-2, "gas now crosses west to east")

-- A pump joined straight to the inlet, with no pipe between, feeds the jar.
local DIRECT: { { pump: string, feed: string, key: string, reversed: boolean } } = {
    { pump = "volume_pump", feed = "outlet_gas", key = "co2", reversed = false },
    { pump = "liquid_pump", feed = "feed", key = "water", reversed = false },
    { pump = "liquid_pump", feed = "feed", key = "water", reversed = true },
}
for _, case in DIRECT do
    local into = if case.reversed then -1 else 1
    local dir = if case.reversed then "west" else "east"
    t.world(
        room(
            { pipe(3 - 2 * into, 1, case.feed), pipe(3 + into, 1) },
            `(3, 2, "player_spawn"), (3, 1, "evaporator", \{ "inverted": {case.reversed} }), `
                .. `({3 - into}, 1, "{case.pump}", \{ "dir": "{dir}", "on": true }),`,
            "",
            true
        ),
        7
    )
    local fed = t.join()
    t.run_seconds(1.5)
    local why = `{case.pump} pointing {dir}`
    expect(3, "standby", "evaporator", "led_ready flange_west flange_east", why .. " joins the inlet")
    local still = assert(t.target_at(fed, 3, 1, "evaporator"))
    t.click(fed, 3, 1, still)
    t.run_ticks(2)
    ui_controls.toggle(fed, "on")
    t.run_seconds(20)
    local arrived = held_in(still, case.key) + pipe_of(3 + into, 1, case.key)
    assert(arrived > 0.5, `{why} feeds the jar, got {arrived} mol of {case.key}`)
end

-- ---------------------------------------------------------------
-- 3. THE ELEMENT GIVES NO MORE HEAT THAN IT DRAWS
-- ---------------------------------------------------------------
t.world(
    room(
        { pipe(5, 1), pipe(6, 1), pipe(7, 1) },
        '(3, 2, "player_spawn"), (2, 1, "evaporator"), (4, 1, "evaporator"),',
        "",
        true
    ),
    7
)
local warm = t.join()
t.run_seconds(1.5)
local jar = assert(t.target_at(warm, 4, 1, "evaporator"))
assert(t.charge(jar, "water", 100, { phase = "liquid", temperature = 293.15 }), "1.8 L of cold water")
t.click(warm, 4, 1, jar)
t.run_ticks(2)
local cold = assert(t.vessel(jar))
ui_controls.toggle(warm, "on")
t.run_seconds(10)
local heated = assert(t.vessel(jar))
local gained_j = (heated.temp_k - cold.temp_k) * cold.heat_capacity_j_per_k
assert(gained_j <= 10000 * 10.5, "ten seconds of 10 kW cannot give more: " .. gained_j .. " J")
assert(gained_j >= 10000 * 9, "and a cold jar takes all of it: " .. gained_j .. " J")

-- ---------------------------------------------------------------
-- 4. NOTHING TO HEAT, NO PIPES, NO POWER, AND A WRECK
-- ---------------------------------------------------------------
t.world(
    room(
        { pipe(5, 1) },
        '(3, 2, "player_spawn"), (2, 1, "evaporator"), (4, 1, "evaporator"),',
        "",
        true
    ),
    7
)
local lone = t.join()
t.run_seconds(1.5)
for _, x in { 2, 4 } do
    t.click(lone, x, 1, assert(t.target_at(lone, x, 1, "evaporator")))
    t.run_ticks(2)
    ui_controls.toggle(lone, "on")
    t.run_seconds(1.5)
end
expect(4, "working", "evaporator", "led_working flange_east", "an empty jar gives the element nothing to do")
assert(not assert(t.light_at(4, 1)).enabled, "so it is not lit and draws nothing")
assert(draws(lone, 4, "evaporator_flange_east"), "a flange on the joined side")
assert(not draws(lone, 4, "evaporator_flange_west"), "and none on the bare one")
expect(2, "working", "evaporator", "led_working", "with no pipe at all it is ready to work")

-- Boils half a mole of water out of `vessel` in a machine with no pipe near it,
-- and answers what the room gained of it, the machine and the vessel.
local function boil_alone(vessel: string): (number, SpecObservedTarget, SpecObservedTarget)
    t.world(
        room({}, '(3, 2, "player_spawn"), (3, 1, "evaporator"),', `(2, 2, "{vessel}"),`, true),
        7
    )
    local alone = t.join()
    t.run_seconds(1.5)
    local glass = assert(t.target_at(alone, 2, 2, vessel))
    if held_in(glass, "water") == 0 then
        assert(t.charge(glass, "water", 0.5, { phase = "liquid", temperature = 293.15 }), "half a mole")
    end
    local stand = assert(t.target_at(alone, 3, 1, "evaporator"))
    t.click(alone, 2, 2, glass)
    t.run_ticks(2)
    t.click(alone, 3, 1, stand)
    t.run_seconds(2)
    t.click(alone, 3, 1, stand)
    t.run_ticks(2)
    local function in_room(): number
        local sum = 0
        for x = 1, 7 do
            for y = 1, 3 do
                local gas = t.room_gas(x, y)
                sum += if gas ~= nil then gas.water or 0 else 0
            end
        end
        return sum
    end
    local before = in_room()
    ui_controls.toggle(alone, "on")
    t.run_seconds(40)
    return in_room() - before, stand, glass
end

local vented = boil_alone("beaker.water")
assert(vented > 0.3, "an open beaker's steam goes into the room: " .. vented)
expect(3, "working", "evaporator", "led_working", "and it is no fault")

local leaked, still, bottle = boil_alone("bottle")
assert(leaked < 0.02, "a corked bottle's does not: " .. leaked)
near(held_in(still, "water") + held_in(bottle, "water"), 0.5, 1e-6, "it is all in the machine and the bottle")
local corked = assert(t.vessel(bottle))
assert(corked.pressure_kpa > 150 and corked.pressure_kpa < 520, "which holds its share: " .. corked.pressure_kpa)

t.world(
    room(
        { pipe(5, 1) },
        '(3, 2, "player_spawn"), (2, 1, "evaporator"), (4, 1, "evaporator", "destroyed"),',
        "",
        false
    ),
    7
)
local dark = t.join()
t.run_seconds(1.5)
expect(2, "off", "evaporator", "", "no power, no lamp")
expect(4, "destroyed", "evaporator_destroyed", "", "a wreck wears nothing, not even a nut on its pipe")
assert(not says(dark, 4, "Its inlet is on the west side and its gas outlet on the east."), "and has no ports")
