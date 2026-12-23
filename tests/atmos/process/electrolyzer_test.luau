local bench = require("@helpers/liquid_bench")
local conduit_matter = require("@helpers/conduit_matter")
local power = require("@helpers/power")
local ui_controls = require("@helpers/ui_controls")

-- The electrolyzer: mapped states and the machine-frame build, then what it
-- does. It splits water 2:1 from its beaker bay or its inlet pipe, lets only
-- gas out and nothing back, needs power, and says what is wrong.

t.world(
    [==[(
    name: "electrolyzer bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    blends: {
        "overcharge": (rows: [("o2:gas", 40.0)], temperature_k: 700.0, amount: total),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "###########",
                "#.....#...#",
                "#.....#...#",
                "#.....#...#",
                "###########",
            ],
            structures: [
                (1, 1, "electrolyzer"),
                (3, 1, "machine_frame", "empty"),
                (5, 1, "electrolyzer", "destroyed"),
                (1, 3, "electrolyzer", "open_empty"),
                (5, 3, "electrolyzer", "open"),
                (8, 2, "electrolyzer", { "blend": "overcharge" }),
                (3, 2, "player_spawn"),
            ],
            conduits: [
                (x: 7, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 9, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            items: [
                (2, 2, "cable_coil", { "units": 5 }),
                (3, 2, "machine_board.electrolyzer"),
                (4, 2, "cable_coil", { "units": 1 }),
                (2, 3, "glass", { "units": 1 }),
                (3, 3, "screwdriver"),
                (4, 3, "crowbar"),
            ],
        ),
    ],
    roof: [
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
    ],
)]==],
    0
)

local p = t.join()
t.run_seconds(0.5)

-- ---------------------------------------------------------------
-- 1. MAPPED STATES, WITH NO POWER, AND A BURST CELL
-- ---------------------------------------------------------------
local MAPPED: { { x: number, y: number, state: string, sprite: string, layers: string } } = {
    { x = 1, y = 1, state = "off", sprite = "electrolyzer", layers = "" },
    { x = 5, y = 1, state = "destroyed", sprite = "electrolyzer_destroyed", layers = "" },
    { x = 1, y = 3, state = "open_empty", sprite = "electrolyzer_open_empty", layers = "electrolyzer_liquid" },
    { x = 5, y = 3, state = "open", sprite = "electrolyzer_open", layers = "" },
}
for _, row in MAPPED do
    local structure = assert(t.structure_at(row.x, row.y), "mapped electrolyzer")
    assert(structure.state == row.state, `expected {row.state}, got {structure.state}`)
    assert(structure.sprite == row.sprite, `{row.state} wears {structure.sprite}`)
    local layers = table.concat(structure.overlays, " ")
    assert(layers == row.layers, `{row.state} stacks {layers}`)
end

t.run_seconds(5.0)
local wreck = assert(t.structure_at(8, 2))
assert(wreck.state == "destroyed", "an overcharged cell bursts, got " .. tostring(wreck.state))
assert(wreck.sprite == "electrolyzer_destroyed", "into the wreck")
assert(#wreck.overlays == 0, "a wreck wears no nuts: " .. table.concat(wreck.overlays, " "))
assert(t.conduit_joined(9, 2, "pipe", "l3") == 0, "and lets go of its pipes")

-- ---------------------------------------------------------------
-- 2. FRAME CONSTRUCTION, PANEL TOGGLES, AND DECONSTRUCTION
-- ---------------------------------------------------------------
local SITE_X, SITE_Y = 3, 1

local function site(): SpecStructureAt
    return assert(t.structure_at(SITE_X, SITE_Y), "structure stands at workbench")
end

local function take(x: number, y: number, id: string)
    assert(t.hands(p).held == nil, "expected empty hand before picking up " .. id)
    local item = assert(t.target_at(p, x, y, id), "expected " .. id .. " on tile")
    t.click(p, x, y, item)
    t.run_ticks(2)
    assert(t.hands(p).held == id, "expected " .. id .. " in hand")
end

local function click_site(id: string)
    local target = assert(t.target_at(p, SITE_X, SITE_Y, id), "expected " .. id .. " at site")
    t.click(p, SITE_X, SITE_Y, target)
end

assert(site().id == "machine_frame" and site().state == "empty", "starts as bare machine_frame")

-- Wire the frame with 5 cable_coil (2s).
take(2, 2, "cable_coil")
click_site("machine_frame")
t.run_seconds(2.5)
assert(site().state == "wired", "5 cable_coil wires the frame")
assert(t.hands(p).held == nil, "all 5 units of the coil were spent")

-- Seat the electrolyzer board.
take(3, 2, "machine_board.electrolyzer")
click_site("machine_frame")
t.run_ticks(2)
assert(site().state == "boarded", "the electrolyzer board clicks in")
assert(t.hands(p).held == nil, "the board is installed")

-- Add 1 cable_coil and 1 glass.
take(4, 2, "cable_coil")
click_site("machine_frame")
t.run_ticks(2)
assert(t.hands(p).held == nil, "the 1 cable_coil part is installed")

take(2, 3, "glass")
click_site("machine_frame")
t.run_ticks(2)
assert(t.hands(p).held == nil, "the 1 glass sheet is installed")

-- Finish with the screwdriver (4s) -> electrolyzer in standby.
take(3, 3, "screwdriver")
click_site("machine_frame")
t.run_seconds(4.5)
assert(site().id == "electrolyzer", "the frame finishes into an electrolyzer")
assert(site().sprite == "electrolyzer", "shut and whole")
-- A new machine learns whether it is fed at the next electrical pass.
power.pass()
t.run_seconds(0.5)
assert(site().state == "off", "with no power it stands dark")

-- Toggle maintenance panel: off -> open -> shut -> open.
local _ = t.messages(p)
click_site("electrolyzer")
t.run_ticks(2)
assert(site().state == "open", "screwdriver opens the panel")
assert(site().sprite == "electrolyzer_open", "wearing the open sprite")
assert(
    table.find(t.messages(p), "You open the electrolyzer's maintenance panel.") ~= nil,
    "reports opening the panel"
)

click_site("electrolyzer")
t.run_seconds(0.5)
assert(site().state == "off", "screwdriver closes the panel")
assert(site().sprite == "electrolyzer", "back to the shut sprite")
assert(
    table.find(t.messages(p), "You close the electrolyzer's maintenance panel.") ~= nil,
    "reports closing the panel"
)

click_site("electrolyzer")
t.run_ticks(2)
assert(site().state == "open", "screwdriver reopens the panel for deconstruction")
assert(site().sprite == "electrolyzer_open", "wearing the open sprite again")

-- Pry apart at open with the crowbar (4s) -> bare machine_frame + board + 6 cable_coil + 1 glass.
t.swap_hands(p)
t.run_ticks(1)
take(4, 3, "crowbar")
local _ = t.messages(p)
click_site("electrolyzer")
t.run_seconds(4.5)

assert(site().id == "machine_frame", "crowbar leaves a machine_frame standing")
assert(site().state == "empty", "the left frame stands in empty state")

local pry_messages = t.messages(p)
assert(
    table.find(pry_messages, "You start prying the electrolyzer apart.") ~= nil,
    "reports starting to pry the electrolyzer apart"
)
assert(
    table.find(pry_messages, "The electrolyzer comes apart, leaving its frame standing.") ~= nil,
    "reports finishing prying the electrolyzer apart"
)

assert(
    t.item_at(SITE_X, SITE_Y, "machine_board.electrolyzer") ~= nil,
    "yields machine_board.electrolyzer on the tile"
)
assert(t.item_at(SITE_X, SITE_Y, "cable_coil") ~= nil, "yields cable_coil on the tile")
assert(
    t.stack_count(assert(t.target_at(p, SITE_X, SITE_Y, "cable_coil"))) == 6,
    "yields all 6 cable_coil (5 frame + 1 board)"
)
assert(t.item_at(SITE_X, SITE_Y, "glass") ~= nil, "yields glass on the tile")
assert(
    t.stack_count(assert(t.target_at(p, SITE_X, SITE_Y, "glass"))) == 1,
    "yields 1 glass sheet"
)

-- ---------------------------------------------------------------
-- 3. AT WORK: A POWERED MACHINE AT (4, 1), PIPES WEST AND EAST
-- ---------------------------------------------------------------
type Site = {
    props: string,
    structures: string?,
    -- The lengths on the inlet side; two of them unless it says otherwise.
    west: { bench.Tile }?,
    east: boolean,
    pools: { bench.Pool },
}

local function plant(setup: Site): number
    local run: { bench.Tile } = if setup.west ~= nil
        then table.clone(setup.west)
        else { { x = 2, y = 1 }, { x = 3, y = 1 } }
    if setup.east then
        run[#run + 1] = { x = 5, y = 1 }
        run[#run + 1] = { x = 6, y = 1 }
    end
    local player = bench.world({
        environment = bench.ONE_G,
        rows = {
            "#########",
            "#.......#",
            "#.......#",
            "#g......#",
            "#########",
        },
        structures = `(4, 2, "player_spawn"), (2, 3, "apn"), (4, 1, "electrolyzer", {setup.props})`
            .. (setup.structures or ""),
        items = `(3, 2, "beaker.water"), (5, 2, "beaker.ethanol"), (4, 3, "multitool"), (5, 3, "screwdriver"), (5, 1, "beaker"), (3, 3, "bottle")`,
        run = run,
        cables = {
            { x = 1, y = 3, channel = "l2" },
            { x = 2, y = 3, channel = "l2" },
            { x = 2, y = 3, channel = "l1" },
            { x = 2, y = 2, channel = "l1" },
            { x = 1, y = 2, channel = "l1" },
            { x = 1, y = 1, channel = "l1" },
            { x = 3, y = 2, channel = "l1" },
            { x = 3, y = 1, channel = "l1" },
            { x = 4, y = 2, channel = "l1" },
            { x = 4, y = 1, channel = "l1" },
        },
        pools = setup.pools,
    })
    power.pass()
    t.run_seconds(0.5)
    return player
end

local function machine_of(player: number): SpecObservedTarget
    local machine = assert(t.target_at(player, 4, 1, "electrolyzer"), "the electrolyzer")
    return machine
end

local function pick(player: number, x: number, y: number, id: string)
    local item = assert(t.target_at(player, x, y, id), "expected " .. id)
    t.click(player, x, y, item)
    t.run_ticks(2)
    assert(t.hands(player).held == id, "expected to hold " .. id)
end

local function use(player: number)
    t.click(player, 4, 1, machine_of(player))
    t.run_seconds(0.5)
end

local function work_bay(player: number)
    t.use_item(player, machine_of(player), "secondary")
    t.run_seconds(0.5)
end

local function expect(state: string, layers: string, why: string)
    local structure = assert(t.structure_at(4, 1))
    assert(structure.state == state, `{why}: expected {state}, got {structure.state}`)
    local worn: { string } = {}
    for _, layer in structure.overlays do
        worn[#worn + 1] = (string.gsub(layer, "^electrolyzer_", ""))
    end
    local got = table.concat(worn, " ")
    assert(got == layers, `{why}: wears {got}`)
end

local function status(player: number): string
    local data = ui_controls.record(ui_controls.state(player).data)
    return ui_controls.text(data.status)
end

local function total(key: string): number
    return t.matter_totals().substances[key] or 0
end

local function in_pipe(x: number, key: string): number
    local gas = assert(conduit_matter.gas(x, 1), "a pipe at " .. x)
    return gas[key] or 0
end

-- Oxygen in the cell and the outlet run. The player breathes the room's, so
-- the world's total will not do.
local function oxygen_made(): number
    local cell = assert(t.vessel_at(4, 1, "electrolyzer")).contents.o2
    return in_pipe(5, "o2") + (if cell ~= nil then cell.gas or 0 else 0)
end

-- What the area box last fed the machine's cable, W.
local function billed(): number
    power.pass()
    return assert(t.ports_at(2, 3, "power")).channels["l1"].out_w
end

local function glows(): boolean
    return assert(t.light_at(4, 1), "the cell has a light").enabled
end

-- The world's water and the machine's oxygen before it starts.
type Books = { water: number, o2: number }

local function open_books(): Books
    assert(total("hydrogen") == 0, "no hydrogen before the machine makes some")
    return { water = total("water"), o2 = oxygen_made() }
end

local function audit(books: Books): number
    local hydrogen = total("hydrogen")
    local water, oxygen = books.water - total("water"), oxygen_made() - books.o2
    assert(math.abs(water - hydrogen) < 1e-4, `{water} mol of water made {hydrogen} mol of H2`)
    assert(math.abs(hydrogen - 2 * oxygen) < 1e-6, `H2 to O2 is 2:1: {hydrogen} to {oxygen}`)
    return hydrogen
end

-- From the beaker, with the wrong beaker first.
do
    local player = plant({ props = `\{"on": true}`, east = true, pools = {} })
    expect("standby", "screen led_standby flange_west flange_east", "on, with nothing to split")
    local idle = billed()
    assert(idle > 0 and idle <= 100, `waiting, it bills only its controls: {idle} W`)
    assert(not glows(), "and the cell is dark")

    pick(player, 5, 2, "beaker.ethanol")
    use(player)
    assert(t.hands(player).held == nil, "the beaker goes in")
    expect(
        "open_beaker",
        "liquid screen led_standby beaker_liquid flange_west flange_east",
        "a loaded beaker shows in the open bay"
    )
    work_bay(player)
    expect("errored", "screen led_errored flange_west flange_east", "ethanol is not water")
    use(player)
    assert(status(player) == "not_water", "the window says why")
    t.run_seconds(2)
    assert(total("hydrogen") == 0, "and nothing comes of it")
    ui_controls.toggle(player, "eject")
    t.run_seconds(0.5)
    assert(t.hands(player).held == "beaker.ethanol", "eject hands it back")
    expect("open_empty", "liquid screen led_standby flange_west flange_east", "and leaves the bay open")

    t.swap_hands(player)
    t.run_ticks(2)
    pick(player, 3, 2, "beaker.water")
    local books = open_books()
    use(player)
    expect(
        "open_beaker",
        "liquid screen led_standby beaker_water flange_west flange_east",
        "water shows in its own blue"
    )
    t.run_seconds(2)
    assert(total("hydrogen") == 0, "an open bay stops it")
    work_bay(player)
    expect("working", "bubbles screen led_working flange_west flange_east", "shut in with water")
    assert(status(player) == "working", "the window follows")
    t.run_seconds(4)
    local early = audit(books)
    -- 20 kW at 287 kJ/mol is 0.07 mol a second.
    assert(early > 0.2 and early < 0.36, `about four seconds' worth: {early} mol`)
    local busy = billed()
    assert(busy > 20000 and busy <= 20100, `splitting, it bills 20 kW more: {busy} W`)
    assert(glows(), "and the cell glows")
    t.run_seconds(8)
    assert(audit(books) > 0.5, "the beaker is split to the end")
    expect("standby", "screen led_standby flange_west flange_east", "and it waits for more")
    assert(billed() <= 100, "back on its controls alone")

    assert(in_pipe(5, "hydrogen") > 0.2, "hydrogen leaves by the east pipe")
    assert(in_pipe(5, "water") < 1e-9, "with no water in it")
    assert(in_pipe(3, "hydrogen") == 0, "and none goes back up the inlet")
end

-- Ice in the beaker: it melts what it splits, and the melting comes out of the
-- same 20 kW, so each second's dose is smaller than water's 0.0697 mol.
do
    local player = plant({ props = `\{"on": true}`, east = true, pools = {} })
    local beaker = assert(t.target_at(player, 5, 1, "beaker"), "an empty beaker")
    local loaded = 0.5
    assert(t.charge(beaker, "water", loaded, { phase = "solid", temperature = 253.15 }), "ice from the planet")
    pick(player, 5, 1, "beaker")
    local books = open_books()
    use(player)
    expect(
        "open_beaker",
        "liquid screen led_standby beaker_water flange_west flange_east",
        "ice shows as the water it becomes"
    )
    work_bay(player)
    expect("working", "bubbles screen led_working flange_west flange_east", "shut in with ice")
    t.run_seconds(4)
    local made = audit(books)
    local left = assert(t.vessel(beaker)).contents.water
    assert((left.solid or 0) > 0.1 and (left.liquid or 0) < 1e-6, "the rest is still frozen")
    -- A mole at 273.15 K: 241.826 kJ of fire, 40.66 + (75.3 - 26.9) * 100 / 1000
    -- of vaporization and (30.5 - 26.9) * (273.15 - 20.28) / 1000 for the
    -- coldest fire; and 6.01 to melt and 0.76 to warm from 253.15 K.
    local dose = 20 / (241.826 + 45.5 + 0.910 + 6.01 + 0.76)
    local doses = math.round(made / dose)
    assert(
        doses >= 3 and math.abs(made / doses - dose) < 2e-4,
        `each dose pays for its melting: {made} mol in {doses}, not {dose} each`
    )
    t.run_seconds(8)
    assert(math.abs(audit(books) - loaded) < 1e-4, "all the ice is split")
    expect("standby", "screen led_standby flange_west flange_east", "and it waits for more")
    assert(in_pipe(5, "o2") > 0.05, "oxygen leaves by the east pipe")
    assert(in_pipe(5, "water") < 1e-9, "with no water in it")
end

-- From the inlet pipe, until the power goes.
do
    plant({
        props = `\{"on": true}`,
        structures = `, (1, 1, "sump_pump", "pumping", \{"pipe": "east", "rate_lps": 50.0})`,
        east = true,
        pools = { { x = 1, y = 1, liters = 30 } },
    })
    t.run_seconds(3)
    expect("working", "bubbles screen led_working flange_west flange_east", "piped water runs it")
    assert(total("hydrogen") > 0.1, "it splits piped water")
    power.cut({ { 1, 3 } }, { { 2, 3 } })
    t.run_seconds(0.5)
    expect("off", "flange_west flange_east", "dead, it shows no light")
    local made = total("hydrogen")
    local cell = assert(t.vessel_at(4, 1, "electrolyzer"))
    assert(cell.moles > 0 and cell.pressure_kpa < 4500, `the cell keeps its gas: {cell.pressure_kpa} kPa`)
    t.run_seconds(3)
    local later = assert(t.vessel_at(4, 1, "electrolyzer"))
    assert(math.abs(later.moles - cell.moles) < 1e-9, "shut in, it goes nowhere")
    assert(total("hydrogen") == made, "and splits nothing")
    assert(in_pipe(5, "hydrogen") > 0, "what it made stays in the pipe")
    assert(in_pipe(5, "water") < 1e-9, "without water")
    assert(t.destroy(assert(t.structure_at(4, 1)).entity) == nil, "the machine is removed")
    t.run_ticks(2)
    assert(math.abs(total("hydrogen") - made) < 1e-9, "and the room gets what the cell held")
end

-- From a pump joined straight to the inlet, with no pipe between.
do
    plant({
        props = `\{"on": true}`,
        structures = `, (3, 1, "sump_pump", "pumping", \{"pipe": "east", "rate_lps": 50.0})`,
        west = {},
        east = true,
        pools = { { x = 3, y = 1, liters = 30 } },
    })
    t.run_seconds(3)
    expect("working", "bubbles screen led_working flange_west flange_east", "a pump against the inlet runs it")
    assert(total("hydrogen") > 0.1, "it splits the pump's water")
end

-- The outlet: nothing comes back through it, and a full one is a fault.
do
    local player = plant({ props = "{}", east = true, pools = {} })
    expect("standby", "screen led_standby flange_west flange_east", "switched off, with power")
    assert(conduit_matter.heat(6, 1, 1.2e7), "press the east pipe far past the ceiling")
    t.run_seconds(2)
    assert(assert(t.vessel_at(4, 1, "electrolyzer")).moles == 0, "nothing flows back in")
    use(player)
    assert(status(player) == "off", "the window says it is off")
    ui_controls.toggle(player, "on")
    t.run_seconds(0.5)
    expect("errored", "screen led_errored flange_west flange_east", "a full outlet")
    assert(status(player) == "outlet_full", "is named")

    -- Swapped with a multitool, the hot pipe is the inlet.
    local look = assert(t.examine(player, 4, 1, machine_of(player)))
    assert(
        string.find(table.concat(look.lines, " "), "water inlet is on the west", 1, true) ~= nil,
        "examine tells inlet from outlet"
    )
    pick(player, 4, 3, "multitool")
    use(player)
    expect("standby", "screen led_standby flange_west flange_east", "the cool pipe takes the gas")
    look = assert(t.examine(player, 4, 1, machine_of(player)))
    assert(
        string.find(table.concat(look.lines, " "), "water inlet is on the east", 1, true) ~= nil,
        "and examine follows the swap"
    )
end

-- With no outlet pipe an open beaker's gas goes into the room.
do
    local player = plant({ props = `\{"on": true}`, east = false, pools = {} })
    expect("standby", "screen led_standby flange_west", "no outlet pipe is no fault")
    pick(player, 3, 2, "beaker.water")
    use(player)
    work_bay(player)
    t.run_seconds(12)
    local cell = assert(t.vessel_at(4, 1, "electrolyzer")).contents.hydrogen
    local kept = if cell ~= nil then cell.gas or 0 else 0
    assert(total("hydrogen") > 0.5, "the beaker is split")
    assert(kept < 0.35 and total("hydrogen") - kept > 0.2, `the room gets the gas; the cell keeps {kept} mol`)
end

-- A corked bottle takes its own gas back, until it will hold no more.
do
    local player = plant({ props = `\{"on": true}`, east = false, pools = {} })
    local bottle = assert(t.target_at(player, 3, 3, "bottle"), "an empty bottle")
    assert(t.charge(bottle, "water", 2, { phase = "liquid", temperature = 293.15 }), "36 mL of water")
    pick(player, 3, 3, "bottle")
    use(player)
    work_bay(player)
    expect("working", "bubbles screen led_working flange_west", "it works with no outlet pipe")
    t.run_seconds(40)
    local held = assert(t.vessel(bottle))
    local cell = assert(t.vessel_at(4, 1, "electrolyzer")).contents.hydrogen
    local gas = held.contents.hydrogen
    assert(gas ~= nil and (gas.gas or 0) > 0, "the hydrogen is in the bottle")
    local inside = (gas.gas or 0) + (if cell ~= nil then cell.gas or 0 else 0)
    assert(math.abs(inside - total("hydrogen")) < 1e-6, "and the machine, and nowhere else")
    assert(held.pressure_kpa < 610, `under what a cork holds: {held.pressure_kpa} kPa`)
    expect("errored", "screen led_errored flange_west", "a full bottle stops it")
end

-- The panel stays shut on an open bay.
do
    local player = plant({ props = `\{"on": true}`, east = false, pools = {} })
    work_bay(player)
    expect("open_empty", "liquid screen led_standby flange_west", "an open bay")
    pick(player, 5, 3, "screwdriver")
    use(player)
    expect("open_empty", "liquid screen led_standby flange_west", "keeps its panel on")
    work_bay(player)
    use(player)
    expect("open", "flange_west", "a shut one gives up its panels")
end

-- Both gases leave together, 2:1. No spark reaches a pipe, so they are safe in
-- one until it is hot enough to light them, at 847 K.
do
    local player = plant({ props = `\{"on": true}`, east = true, pools = {} })
    pick(player, 3, 2, "beaker.water")
    use(player)
    work_bay(player)
    t.run_seconds(12)
    local made = total("hydrogen")
    assert(in_pipe(5, "hydrogen") > 0.2 and in_pipe(5, "o2") > 0.1, "a flammable mix is in the pipe")
    local function heat_to(kelvin: number)
        local need_j = conduit_matter.capacity(6, 1) * (kelvin - assert(conduit_matter.temperature(6, 1)))
        assert(conduit_matter.heat(6, 1, need_j), "heat the pipe")
    end
    heat_to(820)
    t.run_seconds(2)
    assert(math.abs(total("hydrogen") - made) < 1e-6, "short of 847 K none of it burns")
    heat_to(900)
    local before_kpa = assert(conduit_matter.pressure(6, 1))
    local oxygen, water = total("o2"), total("water")
    t.run_seconds(1)
    local burned = made - total("hydrogen")
    assert(burned > 0.1, `past it the pipe burns: {burned} mol`)
    assert(math.abs(oxygen - total("o2") - burned / 2) < 1e-6, "each mole takes half a mole of oxygen")
    assert(math.abs(total("water") - water - burned) < 1e-6, "and makes a mole of water")
    assert(assert(conduit_matter.pressure(6, 1)) > before_kpa, "and the pressure climbs")
end
