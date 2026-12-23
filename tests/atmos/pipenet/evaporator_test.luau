local conduit_matter = require("@helpers/conduit_matter")
local dock = require("@helpers/dock")
local ui_controls = require("@helpers/ui_controls")

-- The evaporator (lib/process/evaporator.luau): liquid in from the inlet or a
-- docked vessel, gas alone out of the outlet, nothing back from either, and a
-- picture for each condition. `steam_generator_test.luau` is the line dock
-- that pools both ways.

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
        "feed": (rows: [("water:liquid", 5.0)], temperature_k: 293.15, amount: total),
        "outlet_gas": (rows: [("co2:gas", 20.0)], temperature_k: 293.15, amount: total),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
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

local function held_in(handle: SpecObservedTarget, key: string): number
    local contents = t.contents(handle)
    assert(contents ~= nil, "that is a vessel")
    return contents[key] or 0.0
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

expect(3, "standby", "evaporator", "led_ready", "powered and switched off")
assert(draws(p, 3, "evaporator_flange_west"), "a flange where the inlet pipe joins")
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
expect(3, "open_beaker", "evaporator_open_beaker", "beaker_fill led_ready", "the bay with the beaker in it")
t.run_seconds(2.5)
expect(3, "standby", "evaporator", "liquid led_ready", "loaded")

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
assert(data.inlet == "west" and data.status == "standby", "and says which is which")
local dial = ui_controls.record(assert(data.target_k, "missing target_k dial"))
near(ui_controls.number(dial.value), 400, 1e-9, "its dial opens above water's boil")

local ethanol_before = assert(t.matter_totals().substances.ethanol)
ui_controls.toggle(p, "on")
t.run_seconds(1.5)
expect(3, "working", "evaporator", "boil bubbles heater led_working", "heating a wet jar")
assert(assert(t.light_at(3, 1)).enabled, "the element lights the room")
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
expect(3, "open", "evaporator_open", "", "the maintenance panel off")
t.run_seconds(1.5)
expect(3, "open", "evaporator_open", "", "and it stays off")

-- ---------------------------------------------------------------
-- 2. TURNED ROUND, AGAINST A FULL OUTLET, AND WITH NO OUTLET AT ALL
-- ---------------------------------------------------------------
t.world(
    room(
        { pipe(1, 1, "outlet_gas"), pipe(3, 1) },
        '(3, 2, "player_spawn"), (2, 1, "evaporator", { "dir": "west" }), (4, 1, "evaporator", { "dir": "west" }),',
        "",
        true
    ),
    7
)
local w = t.join()
t.run_seconds(1.5)
assert(
    says(w, 2, "Its inlet is on the east side and its gas outlet on the west."),
    "a machine placed facing west swaps its ports"
)
for _, x in { 2, 4 } do
    t.click(w, x, 1, assert(t.target_at(w, x, 1, "evaporator")))
    t.run_ticks(2)
    ui_controls.toggle(w, "on")
    t.run_seconds(1.5)
end
expect(2, "working", "evaporator", "heater led_working", "heating a dry jar")
t.run_seconds(15)
local outlet = pipe_of(1, 1, "co2")
assert(outlet > 1.0, "the outlet run holds its gas: " .. outlet)
assert(held_in(assert(t.target_at(w, 2, 1, "evaporator")), "co2") == 0, "none of it enters the jar")
assert(pipe_of(3, 1, "co2") == 0, "or the inlet")

-- The second machine faces the same way, so the shared run is its outlet.
-- Its inlet stands bare and shows no flange.
assert(draws(w, 4, "evaporator_flange_west"), "a flange on the joined side")
assert(not draws(w, 4, "evaporator_flange_east"), "and none on the bare one")

-- ---------------------------------------------------------------
-- 3. NO OUTLET PIPE, NO POWER, AND A WRECK
-- ---------------------------------------------------------------
t.world(room({}, '(3, 2, "player_spawn"), (3, 1, "evaporator"),', "", true), 7)
local lone = t.join()
t.run_seconds(1.5)
t.click(lone, 3, 1, assert(t.target_at(lone, 3, 1, "evaporator")))
t.run_ticks(2)
ui_controls.toggle(lone, "on")
t.run_seconds(1.5)
expect(3, "errored", "evaporator", "led_fault", "no pipe to send the gas down")
assert(says(lone, 3, "Its lamp is red: there is no pipe on its outlet."), "and it says why")

t.world(
    room(
        {},
        '(3, 2, "player_spawn"), (2, 1, "evaporator"), (4, 1, "evaporator", "destroyed"),',
        "",
        false
    ),
    7
)
local dark = t.join()
t.run_seconds(1.5)
expect(2, "off", "evaporator", "", "no power, no lamp")
expect(4, "destroyed", "evaporator_destroyed", "", "a wreck wears nothing")
assert(not says(dark, 4, "Its inlet is on the west side and its gas outlet on the east."), "and has no ports")
