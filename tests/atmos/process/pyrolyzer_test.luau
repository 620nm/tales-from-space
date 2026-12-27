local conduit_matter = require("@helpers/conduit_matter")
local ui_controls = require("@helpers/ui_controls")
local pyrolyzer_look = t.content_module("process/pyrolyzer_look") :: any

-- The pyrolyzer: what each state shows, building and taking it apart, naphtha
-- cracked off a pipe into resin and methane, the one-way gas outlet, the bay,
-- and what happens with no power or too much pressure. Methane burning is
-- tests/chemistry/organics/methane_plume_fire_test.luau.

local FLAVOR = "A squat electric furnace piped to a small cabinet, with a drawer under its door."

t.world(
    [==[(
    name: "pyrolyzer bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#.......#",
                "#.......#",
                "#########",
            ],
            structures: [
                (1, 1, "pyrolyzer", "standby"),
                (2, 1, "pyrolyzer", "off"),
                (6, 1, "pyrolyzer", "working"),
                (7, 1, "pyrolyzer", "open"),
                (1, 3, "pyrolyzer", "open_empty"),
                (7, 3, "pyrolyzer", "destroyed"),
                (4, 1, "machine_frame"),
                (4, 2, "player_spawn"),
            ],
            items: [
                (3, 1, "cable_coil", { "units": 5 }),
                (5, 1, "cable_coil", { "units": 1 }),
                (3, 2, "machine_board.pyrolyzer"),
                (5, 2, "glass", { "units": 1 }),
                (3, 3, "screwdriver"),
                (5, 3, "crowbar"),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==],
    0
)

local p = t.join()
t.run_seconds(1)

local SITE_X, SITE_Y = 4, 1

local function site(): SpecStructureAt
    return assert(t.structure_at(SITE_X, SITE_Y), "expected structure at workbench site")
end

local function take(x: number, y: number, id: string)
    assert(t.hands(p).held == nil, "expected empty hand before picking up " .. id)
    local target = assert(t.target_at(p, x, y, id), "expected " .. id .. " on tile")
    t.click(p, x, y, target)
    t.run_ticks(2)
    assert(t.hands(p).held == id, "expected " .. id .. " in hand")
end

-- ---------------------------------------------------------------
-- 1. Map-placed states, sprites, and examine prose.
-- ---------------------------------------------------------------
-- No cable reaches this bench: every shut machine is dark whatever it was
-- placed as, and none has a lamp or a fire.
local mapped: { { x: number, y: number, state: string, sprite: string } } = {
    { x = 1, y = 1, state = "off", sprite = "pyrolyzer" },
    { x = 2, y = 1, state = "off", sprite = "pyrolyzer" },
    { x = 6, y = 1, state = "off", sprite = "pyrolyzer" },
    { x = 7, y = 1, state = "open", sprite = "pyrolyzer_open" },
    { x = 1, y = 3, state = "open_empty", sprite = "pyrolyzer_open_empty" },
    { x = 7, y = 3, state = "destroyed", sprite = "pyrolyzer_destroyed" },
}

for _, row in mapped do
    local unit = assert(t.structure_at(row.x, row.y), "mapped pyrolyzer at " .. row.state)
    assert(unit.id == "pyrolyzer", "expected pyrolyzer id")
    assert(unit.state == row.state, "expected state " .. row.state .. ", got " .. tostring(unit.state))
    assert(
        unit.sprite == row.sprite,
        "expected sprite " .. row.sprite .. " for state " .. row.state .. ", got " .. tostring(unit.sprite)
    )
    -- Neighbors on this bench join mouth to mouth, which shows a nut.
    for _, layer in unit.overlays do
        assert(string.find(layer, "flange", 1, true) ~= nil, row.state .. " is dark, but wears " .. layer)
        assert(row.state ~= "destroyed", "a wreck wears no nut")
    end

    local target = assert(t.target_at(p, row.x, row.y, "pyrolyzer"), "targetable pyrolyzer")
    local look = assert(t.examine(p, row.x, row.y, target), "pyrolyzer answers examine")
    assert(look.title == "pyrolyzer", "expected examine title pyrolyzer, got " .. look.title)
    assert(look.sprite == row.sprite, "examine sprite matches state sprite")
    assert(table.find(look.lines, FLAVOR) ~= nil, "examine includes flavor prose")
end

-- ---------------------------------------------------------------
-- 2. Frame construction, panel toggling, and deconstruction.
-- ---------------------------------------------------------------
assert(site().id == "machine_frame" and site().state == "empty", "starts as an empty machine frame")

-- Wire the frame with 5 cable_coil (2s).
take(3, 1, "cable_coil")
t.click(p, SITE_X, SITE_Y, assert(t.target_at(p, SITE_X, SITE_Y, "machine_frame")))
t.run_seconds(2.5)
assert(site().state == "wired", "five lengths of cable wire the frame")
assert(t.hands(p).held == nil, "wiring consumes the five-unit coil")

-- Insert machine_board.pyrolyzer.
take(3, 2, "machine_board.pyrolyzer")
t.click(p, SITE_X, SITE_Y, assert(t.target_at(p, SITE_X, SITE_Y, "machine_frame")))
t.run_ticks(2)
assert(site().state == "boarded", "the pyrolyzer board clicks into place")
assert(t.hands(p).held == nil, "the board is installed")

-- Add 1 cable_coil and 1 glass.
take(5, 1, "cable_coil")
t.click(p, SITE_X, SITE_Y, assert(t.target_at(p, SITE_X, SITE_Y, "machine_frame")))
t.run_ticks(2)
assert(t.hands(p).held == nil, "one unit of cable is installed")

take(5, 2, "glass")
t.click(p, SITE_X, SITE_Y, assert(t.target_at(p, SITE_X, SITE_Y, "machine_frame")))
t.run_ticks(2)
assert(t.hands(p).held == nil, "one sheet of glass is installed")

-- Finish assembly with screwdriver (4s) -> pyrolyzer, dark here.
take(3, 3, "screwdriver")
t.click(p, SITE_X, SITE_Y, assert(t.target_at(p, SITE_X, SITE_Y, "machine_frame")))
t.run_seconds(4.5)
assert(site().id == "pyrolyzer", "the frame becomes a pyrolyzer")
-- The next electrical pass finds no cable under it.
t.run_seconds(3)
assert(site().state == "off", "a new pyrolyzer with no cable is dark, got " .. tostring(site().state))
assert(site().sprite == "pyrolyzer", "wearing the shut case")

-- Toggle maintenance panel with screwdriver: shut -> open -> shut -> open.
local _ = t.messages(p)
t.click(p, SITE_X, SITE_Y, assert(t.target_at(p, SITE_X, SITE_Y, "pyrolyzer")))
t.run_ticks(2)
assert(site().state == "open" and site().sprite == "pyrolyzer_open", "screwdriver opens the panel")
assert(
    table.find(t.messages(p), "You open the pyrolyzer's maintenance panel.") ~= nil,
    "opening the panel reports its message"
)

t.click(p, SITE_X, SITE_Y, assert(t.target_at(p, SITE_X, SITE_Y, "pyrolyzer")))
t.run_ticks(2)
assert(site().state == "off" and site().sprite == "pyrolyzer", "screwdriver closes the panel")
assert(
    table.find(t.messages(p), "You close the pyrolyzer's maintenance panel.") ~= nil,
    "closing the panel reports its message"
)

t.click(p, SITE_X, SITE_Y, assert(t.target_at(p, SITE_X, SITE_Y, "pyrolyzer")))
t.run_ticks(2)
assert(site().state == "open" and site().sprite == "pyrolyzer_open", "screwdriver reopens the panel")

-- Deconstruct open pyrolyzer with crowbar (4s) -> empty machine_frame + board + 6 cable_coil + 1 glass.
t.swap_hands(p)
t.run_ticks(1)
take(5, 3, "crowbar")
local _ = t.messages(p)
t.click(p, SITE_X, SITE_Y, assert(t.target_at(p, SITE_X, SITE_Y, "pyrolyzer")))
t.run_seconds(4.5)

assert(site().id == "machine_frame" and site().state == "empty", "deconstruction leaves an empty machine frame")
assert(
    table.find(t.messages(p), "The pyrolyzer comes apart, leaving its frame standing.") ~= nil,
    "deconstruction reports completion"
)
assert(t.item_at(SITE_X, SITE_Y, "machine_board.pyrolyzer") ~= nil, "the pyrolyzer board is yielded on the tile")
assert(t.item_at(SITE_X, SITE_Y, "cable_coil") ~= nil, "cable coil is yielded on the tile")
assert(
    t.stack_count(assert(t.target_at(p, SITE_X, SITE_Y, "cable_coil"))) == 6,
    "six lengths of cable (five frame + one board) come back"
)
assert(t.item_at(SITE_X, SITE_Y, "glass") ~= nil, "glass is yielded on the tile")
assert(
    t.stack_count(assert(t.target_at(p, SITE_X, SITE_Y, "glass"))) == 1,
    "one glass sheet comes back"
)

-- ---------------------------------------------------------------
-- 3. Naphtha off a pipe: resin in the drawer, methane down the outlet.
-- ---------------------------------------------------------------
local PLANT = [==[(
    name: "pyrolyzer plant",
    environment: (gravity_m_s2: Exact(9.80665)),
    blends: {
        "naphtha_drum": (rows: [("naphtha", 20.0)], temperature_k: 293.15, amount: total),
        "methane_drum": (rows: [("methane", 200.0)], temperature_k: 293.15, amount: total),
        "slurry_drum": (rows: [("tholin_slurry", 2.0)], temperature_k: 200.0, amount: total),
        "carbon_crust": (rows: [("carbon", 4.8)], temperature_k: 293.15, amount: total),
        "iron_bed": (rows: [("iron", 0.2)], temperature_k: 293.15, amount: total),
        // 700 kPa in the furnace's 20 L, over its 600 kPa stop.
        "held_gas": (rows: [("methane", 1.53)], temperature_k: 1100.0, amount: total),
        "short_drawer": (rows: [("polymer_resin", 0.0999995)], temperature_k: 320.0, amount: total),
        // 1026 mL, over the drawer's 1000.
        "full_drawer": (rows: [("polymer_resin", 9.6)], temperature_k: 1100.0, amount: total),
        // Air in the furnace, which nothing in the machine lets in.
        "air_leak": (rows: [("methane", 0.5), ("o2", 0.2), ("n2", 0.752)], temperature_k: 1100.0, amount: total),
        "burst_charge": (rows: [("n2", 20.0)], temperature_k: 1100.0, amount: total),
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
                "#......%s#",
                "#########",
            ],
            conduits: [%s],
            structures: [
                (3, 2, "player_spawn"),
                (1, 1, "connector_port", { "pipe": "east" }),
                (1, 1, %s),
                (3, 1, "pyrolyzer", %s),
                %s
            ],
            items: [(2, 2, "beaker.water"), (4, 2, "bottle"), (4, 1, "beaker")],
        ),
    ],
    roof: [".........", ".........", ".........", "........."],
)]==]

-- A tank on the port and a pump standing between that port and the inlet.
type PumpedFeed = { pump: string, tank: string, blend: string }

local function plant(powered: boolean, props: string, pipes: { number }?, pumped: PumpedFeed?): number
    local conduits: { string } = {}
    for _, x in pipes or { 2, 4, 5 } do
        conduits[#conduits + 1] =
            `(x: {x}, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15)`
    end
    for x = 1, 7 do
        for y = 1, 2 do
            for _, channel in { "l1", "l2" } do
                conduits[#conduits + 1] =
                    `(x: {x}, y: {y}, conduit: "power", channel: "{channel}", kind: "cable", facing: 15)`
            end
        end
    end
    -- The box carries a battery, so a plant without power has none.
    local generator = if powered then "g" else "."
    local box = if powered then '(6, 2, "apn"),' else ""
    local tank = '"dewar", { "blend": "naphtha_drum" }'
    if pumped ~= nil then
        tank = `"{pumped.tank}", \{ "blend": "{pumped.blend}" }`
        box ..= `(2, 1, "{pumped.pump}", \{ "dir": "east", "on": true }),`
    end
    t.world(PLANT:format(generator, table.concat(conduits, ", "), tank, props, box), 0)
    local player = t.join()
    t.run_seconds(4)
    return player
end

local function furnace(): SpecStructureAt
    return assert(t.structure_at(3, 1), "the furnace stands")
end

local function wears(): string
    local names: { string } = {}
    for _, layer in furnace().overlays do
        names[#names + 1] = (string.gsub(layer, "pyrolyzer_", ""))
    end
    return table.concat(names, " ")
end

local function solid(substance: string): number
    local held = assert(t.vessel_at(3, 1, "pyrolyzer")).contents[substance]
    return if held ~= nil then held.solid or 0 else 0
end

local function gas_in(x: number, substance: string): number
    return assert(conduit_matter.gas(x, 1))[substance] or 0
end

local function open_panel(player: number)
    t.click(player, 3, 1, assert(t.target_at(player, 3, 1, "pyrolyzer")))
    t.run_ticks(2)
end

local function examined(player: number): string
    local look = assert(t.examine(player, 3, 1, assert(t.target_at(player, 3, 1, "pyrolyzer"))))
    return table.concat(look.lines, " ")
end

local q = plant(true, "{}")
assert(furnace().state == "standby", "powered and switched off, got " .. tostring(furnace().state))
assert(wears() == "lamp_idle flange_west flange_east", "idle looks: " .. wears())
assert(string.find(examined(q), "inlet is on the west", 1, true) ~= nil, "examine names the inlet side")

open_panel(q)
ui_controls.toggle(q, "on")
t.run_seconds(60)
assert(furnace().state == "working", "it runs on piped naphtha, got " .. tostring(furnace().state))
assert(wears() == "fire lamp_working flange_west flange_east", "working looks: " .. wears())
assert(assert(t.light_at(3, 1)).emits, "the fire lights the room")

local resin = solid("polymer_resin")
assert(resin > 1.0, "a minute makes ten pellets' worth of resin, got " .. resin)
assert(solid("ash") == 0, "none of it chars to ash")
local inside = assert(t.vessel_at(3, 1, "pyrolyzer")).contents["methane"]
local kept = if inside ~= nil then inside.gas or 0 else 0
local sent = gas_in(5, "methane")
assert(sent > 0.5, "fuel gas goes down the outlet, got " .. sent)
assert(gas_in(2, "methane") == 0, "none comes back up the inlet")
-- 4 C8H16 -> 3 resin + 4 CH4 + 4 C
assert(math.abs(kept + sent - resin * 4 / 3) < 1e-3, "four methane for three resin")
assert(math.abs(solid("carbon") - resin * 4 / 3) < 1e-3, "four carbon for three resin")

ui_controls.script_action(q, "take_pellets")
t.run_ticks(2)
local pellets = 0
for _, id in t.items_at(3, 1) do
    if id == "resin_pellet" then
        pellets += 1
    end
end
assert(pellets == 10, "a press takes ten pellets, got " .. pellets)

-- Switched off it stops; turned round, the old outlet feeds nothing back.
ui_controls.toggle(q, "on")
t.run_seconds(3)
assert(furnace().state == "standby", "switched off")
ui_controls.script_action(q, "reverse_flow")
t.run_ticks(2)
assert(string.find(examined(q), "inlet is on the east", 1, true) ~= nil, "the sides trade places")
ui_controls.toggle(q, "on")
t.run_seconds(2)
local before = solid("polymer_resin")
t.run_seconds(10)
assert(math.abs(solid("polymer_resin") - before) < 1e-9, "naphtha at the outlet is never drawn in")

-- The bay: a vessel opens the door, the switch shuts it.
ui_controls.toggle(q, "on")
local glass = assert(t.target_at(q, 2, 2, "beaker.water"))
t.click(q, 2, 2, glass)
t.run_ticks(2)
t.click(q, 3, 1, assert(t.target_at(q, 3, 1, "pyrolyzer")))
t.run_ticks(3)
assert(furnace().state == "open_beaker", "the beaker shows in the open bay, got " .. tostring(furnace().state))
assert(wears() == "contents lamp_idle flange_west flange_east", "bay looks: " .. wears())
local tint: SpecColor? = nil
for _, layer in t.seen(q, assert(t.target_at(q, 3, 1, "pyrolyzer"))).layers do
    if layer.sprite == "pyrolyzer_contents" then
        tint = layer.color
    end
end
assert(tint == pyrolyzer_look.WATER_TINT, "water reads cyan, not its own gray, got " .. tostring(tint))
t.use_item(q, assert(t.target_at(q, 3, 1, "pyrolyzer")), "secondary")
t.run_seconds(1)
assert(furnace().state == "standby", "the other button shuts the door")
if t.ui_document(q) == nil then
    open_panel(q)
end
ui_controls.script_action(q, "eject")
t.run_ticks(3)
assert(furnace().state == "open_empty", "taking the vessel leaves the bay open and empty")
assert(t.hands(q).held == "beaker.water", "and hands it over")

-- The beaker as feed: its naphtha is cracked and its iron becomes the bed,
-- its water stays, and methane at the inlet then makes hydrogen.
assert(t.charge(glass, "naphtha", 0.1, { phase = "liquid" }), "naphtha poured in")
assert(t.charge(glass, "iron", 0.2, { phase = "solid" }), "iron poured in")
local water = assert(t.contents(glass)).water
t.click(q, 3, 1, assert(t.target_at(q, 3, 1, "pyrolyzer")))
t.run_ticks(3)
local drawer = solid("polymer_resin")
ui_controls.toggle(q, "on")
t.run_seconds(30)
assert(math.abs(solid("iron") - 0.2) < 1e-6, "the iron goes to the bed, got " .. solid("iron"))
assert(math.abs(solid("polymer_resin") - drawer - 0.075) < 1e-4, "0.1 mol of naphtha makes 0.075 of resin")
assert(math.abs(assert(t.contents(glass)).water - water) < 0.01, "the water stays in the glass")
assert(solid("ash") == 0, "still no ash")
assert(gas_in(2, "hydrogen") > 0.01, "hydrogen leaves by the west side, got " .. gas_in(2, "hydrogen"))

-- Raking waits for the switch, then fills the glass with cold solids.
ui_controls.script_action(q, "rake")
t.run_ticks(2)
assert((assert(t.contents(glass)).carbon or 0) == 0, "a running furnace is not raked")
ui_controls.toggle(q, "on")
t.run_seconds(3)
ui_controls.script_action(q, "rake")
t.run_ticks(2)
assert((assert(t.contents(glass)).carbon or 0) > 0.01, "the drawer goes in the glass")
assert(assert(t.holder_k(glass)) < 330, "and is cool enough to hold, got " .. tostring(t.holder_k(glass)))
assert(#t.script_errors() == 0, "nothing failed on the way")

-- ---------------------------------------------------------------
-- 4. The two stops: a blocked outlet and a full drawer. Each shows the red
--    lamp, takes no feed, and runs on by itself once it is cleared.
-- ---------------------------------------------------------------
local function assert_stopped(player: number, why: string, substance: string?)
    local held = solid("polymer_resin")
    t.run_seconds(3)
    assert(furnace().state == "errored", why .. " stops it, got " .. tostring(furnace().state))
    assert(wears() == "lamp_fault flange_west flange_east", why .. " looks: " .. wears())
    assert(not assert(t.light_at(3, 1)).emits, why .. ": the fire is out")
    assert(string.find(examined(player), why, 1, true) ~= nil, "examine gives the reason: " .. why)
    assert(math.abs(solid("polymer_resin") - held) < 1e-9, why .. ": nothing is cracked")
    local feed = assert(t.vessel_at(3, 1, "pyrolyzer")).contents[substance or "naphtha"]
    assert(feed == nil, why .. ": no feed goes in")
end

-- Heat holds the outlet run over the furnace's own pressure; cooling it
-- again is the outlet clearing.
local OUTLET_HEAT_J = 8e5
local function pressure_stop(player: number, substance: string)
    assert(conduit_matter.heat(5, 1, OUTLET_HEAT_J), "the outlet run is heated")
    assert(assert(conduit_matter.pressure(5, 1)) > 700, "past what the furnace holds")
    open_panel(player)
    ui_controls.toggle(player, "on")
    t.run_seconds(1)
    assert_stopped(player, "gas is not leaving by the outlet", substance)
    assert(conduit_matter.heat(5, 1, -OUTLET_HEAT_J), "the outlet run cools")
    t.run_seconds(5)
    assert(furnace().state == "working", "a clear outlet starts it again, got " .. tostring(furnace().state))
    assert(solid("polymer_resin") > 0, "and it cracks its feed")
end

pressure_stop(plant(true, '{ "blend": "held_gas" }'), "naphtha")
local pumped = plant(
    true,
    '{ "blend": "held_gas" }',
    { 4, 5 },
    { pump = "liquid_pump", tank = "dewar", blend = "slurry_drum" }
)
pressure_stop(pumped, "tholin_slurry")

-- With no pipes at all it cracks what is docked. A corked bottle takes the
-- methane back; an open beaker's goes into the room, once the furnace, which
-- starts empty, is over room pressure.
local DOSE_MOL = 0.32
for y, id in { "beaker", "bottle" } do
    local alone = plant(true, "{}", {})
    local docked = assert(t.target_at(alone, 4, y, id), id)
    assert(t.charge(docked, "naphtha", DOSE_MOL, { phase = "liquid", temperature = 293.15 }), "a dose of naphtha")
    t.click(alone, 4, y, docked)
    t.run_ticks(2)
    t.click(alone, 3, 1, assert(t.target_at(alone, 3, 1, "pyrolyzer")))
    t.run_ticks(4)
    open_panel(alone)
    ui_controls.toggle(alone, "on")
    t.run_seconds(3)
    assert(furnace().state == "working", id .. ": it works, got " .. tostring(furnace().state))
    t.run_seconds(25)
    assert(math.abs(solid("polymer_resin") - DOSE_MOL * 3 / 4) < 1e-3, id .. ": all of it cracks, got " .. solid("polymer_resin"))
    assert(solid("ash") == 0, "none of it chars")
    local held = assert(t.vessel(docked)).contents.methane
    local back = if held ~= nil then held.gas or 0 else 0
    local chamber = assert(t.vessel_at(3, 1, "pyrolyzer")).contents.methane
    local still = if chamber ~= nil then chamber.gas or 0 else 0
    if id == "bottle" then
        assert(back > 0, "the bottle takes methane back")
        assert(math.abs(back + still - DOSE_MOL) < 1e-3, `and none escapes: {back} and {still}`)
        assert(assert(t.vessel(docked)).temp_k < 480, "cooled on its way in")
    else
        assert(back + still < DOSE_MOL - 0.05, `the room gets the rest: {back} and {still}`)
        -- 1100 K methane in a tile of cold air is a warm tile, far under 813 K.
        assert(#t.ledger_rows("IgnitionAt") == 0, "and does not light in it")
    end
end

-- Raw gas cannot be discharged safely into a crew compartment. Above
-- ambient pressure an unpiped furnace vents both nitrogen cuts into the room.
do
    local worker = plant(true, "{}", {})
    t.set_round_flag("lunatic/tfs:breathing", true)
    local cup = assert(t.target_at(worker, 4, 1, "beaker"))
    assert(t.charge(cup, "tholin_slurry", 0.4, { phase = "liquid", temperature = 200 }))
    t.click(worker, 4, 1, cup)
    t.run_ticks(2)
    t.click(worker, 3, 1, assert(t.target_at(worker, 3, 1, "pyrolyzer")))
    t.run_ticks(4)
    open_panel(worker)
    ui_controls.toggle(worker, "on")
    t.run_seconds(40)
    local plume = assert(t.room_gas(3, 1))
    assert((plume.hcn or 0) > 0 and (plume.ammonia or 0) > 0, "both toxic gases vent at the outlet")
    local lungs = false
    for _, row in t.ledger_rows("lunatic/tfs:inhaled") do
        if ui_controls.record(row.fields).substance == "hcn" then
            lungs = true
        end
    end
    assert(lungs and ui_controls.number(t.health(worker).oxy) > 0, "HCN in the room poisons the operator")
end

-- A pump joined straight to the inlet, with no pipe between, feeds it: naphtha
-- as a liquid, and methane as a gas over a bed of iron.
plant(true, "{ \"on\": true }", { 4, 5 }, { pump = "liquid_pump", tank = "dewar", blend = "naphtha_drum" })
t.run_seconds(20)
assert(furnace().state == "working", "it runs on pumped naphtha, got " .. tostring(furnace().state))
assert(wears() == "fire lamp_working flange_west flange_east", "joined on both sides: " .. wears())
assert(solid("polymer_resin") > 0.1, "and makes resin, got " .. solid("polymer_resin"))

plant(
    true,
    "{ \"on\": true, \"blend\": \"iron_bed\" }",
    { 4, 5 },
    { pump = "volume_pump", tank = "canister", blend = "methane_drum" }
)
t.run_seconds(30)
assert(furnace().state == "working", "it runs on pumped methane, got " .. tostring(furnace().state))
assert(gas_in(5, "hydrogen") > 0.01, "and makes hydrogen, got " .. gas_in(5, "hydrogen"))

local short = plant(true, '{ "blend": "short_drawer" }')
open_panel(short)
ui_controls.script_action(short, "take_pellets")
t.run_ticks(2)
assert(t.item_at(3, 1, "resin_pellet") == nil, "the press never rounds a short charge up to a pellet")
assert(math.abs(solid("polymer_resin") - 0.0999995) < 1e-10, "a refused press leaves the resin")

local full = plant(true, "{ \"blend\": \"full_drawer\" }")
open_panel(full)
ui_controls.toggle(full, "on")
t.run_seconds(1)
assert_stopped(full, "the drawer is full")
ui_controls.script_action(full, "take_pellets")
t.run_ticks(2)
local emptied = solid("polymer_resin")
assert(math.abs(emptied - 8.6) < 1e-6, "ten pellets come out, leaving " .. emptied)
t.run_seconds(5)
assert(furnace().state == "working", "room in the drawer starts it again, got " .. tostring(furnace().state))
assert(solid("polymer_resin") > emptied, "and it cracks its feed")

-- ---------------------------------------------------------------
-- 5. No power, no heat; too much pressure, no furnace.
-- ---------------------------------------------------------------
plant(false, "{ \"on\": true }")
t.run_seconds(20)
assert(furnace().state == "off", "dark without power, got " .. tostring(furnace().state))
assert(wears() == "flange_west flange_east", "no lamp and no fire: " .. wears())
assert(solid("polymer_resin") == 0, "and it cracks nothing")

-- On the box's battery alone, the lit element is what the meter sees.
local r = plant(true, "{}")
local generator = assert(t.structure_at(7, 2), "the generator")
assert(t.destroy(generator.entity) == nil, "the generator is gone")
t.run_seconds(4)
local function drained(seconds: number): number
    local from = assert(t.store_at(6, 2)).charge_j
    t.run_seconds(seconds)
    return (from - assert(t.store_at(6, 2)).charge_j) / seconds
end
local idle_w = drained(20)
open_panel(r)
ui_controls.toggle(r, "on")
t.run_seconds(4)
local firing_w = drained(20)
assert(firing_w - idle_w > 2900 and firing_w - idle_w < 3200, `firing draws the element: {idle_w} -> {firing_w} W`)

plant(true, "{ \"blend\": \"burst_charge\" }")
t.run_seconds(8)
assert(furnace().state == "destroyed", "past its rating it bursts, got " .. tostring(furnace().state))
assert(furnace().sprite == "pyrolyzer_destroyed", "the wreck")
assert(wears() == "", "with no nuts, lamp or fire on it: " .. wears())

-- Methane lights itself at 813 K, so air in a hot furnace burns, and the burn
-- takes it past its rating.
plant(true, "{ \"blend\": \"air_leak\" }")
t.run_seconds(8)
assert(furnace().state == "destroyed", "air in a hot furnace bursts it, got " .. tostring(furnace().state))

-- 6. A docked cup takes precedence over piped naphtha. Room for 0.2 mol
-- of carbon lets just 0.1 mol of slurry through, enough for one pellet.
local operator = plant(true, '{ "blend": "carbon_crust" }')
local function panel(): ui_controls.Record
    return ui_controls.record(ui_controls.state(operator).data)
end

local function expect_dial(feed: string, low: number, high: number, target: number)
    local view = panel()
    local dial = ui_controls.record(view.target_k)
    assert(view.feed == feed, "the dial follows " .. feed)
    assert(dial.min == low and dial.max == high, "the dial spans the range for " .. feed)
    assert(dial.value == target, "expected " .. target .. " K for " .. feed)
end

open_panel(operator)
expect_dial("naphtha", 1000, 1150, 1100)
local cup = assert(t.target_at(operator, 4, 1, "beaker"))
assert(t.charge(cup, "tholin_slurry", 0.15, { phase = "liquid", temperature = 200 }))
t.click(operator, 4, 1, cup)
t.run_ticks(2)
t.click(operator, 3, 1, assert(t.target_at(operator, 3, 1, "pyrolyzer")))
t.run_seconds(1)
if t.ui_document(operator) == nil then
    open_panel(operator)
end
expect_dial("tholin_slurry", 520, 850, 700)
ui_controls.set(operator, "temperature", 750)
t.run_ticks(3)
expect_dial("tholin_slurry", 520, 850, 750)
ui_controls.toggle(operator, "on")

-- Even the bare 3 kW element needs over six seconds just to warm the crust.
t.run_seconds(5)
local warming = assert(t.vessel_at(3, 1, "pyrolyzer"))
assert(warming.temp_k > 293.15 and warming.temp_k < 750, "the warmup takes time")
assert(solid("polymer_resin") == 0, "feed waits for a hot bed")
local excess = ui_controls.number(panel().hot_spot_k)
assert(excess > 0 and excess < 75, "a partially fouled bed develops hot spots")
-- With almost twice the thermal resistance, the element needs about 14 s
-- to heat the bed and another 13 s for the dose at 200 K.
t.run_seconds(13)
local partial = solid("polymer_resin")
assert(partial > 0 and partial < 0.1, "the fouled bed meters the cold feed")
assert(assert(t.vessel_at(3, 1, "pyrolyzer")).temp_k > 750, "the hot bed exceeds the dial")
t.run_seconds(42)
local charge = assert(t.vessel_at(3, 1, "pyrolyzer"))
assert(furnace().state == "errored" and panel().status == "drawer_full", "carbon trips the cutout")
local trip = panel()
assert(trip.carbon_limit_mol == 5, "the panel shows the five-mole limit")
assert(math.abs(ui_controls.number(trip.hot_spot_k) - 75) < 1e-4, "the hot spot reaches its cap")
assert(math.abs(solid("carbon") - 5) < 1e-4, "the last dose respects the carbon limit")
assert(math.abs(solid("polymer_resin") - 0.1) < 1e-4, "one mole of resin per mole of slurry")
assert(math.abs(assert(t.contents(cup)).tholin_slurry - 0.05) < 1e-4, "excess slurry stays in the cup")
local outlet = assert(conduit_matter.gas(5, 1))
local expected_gas: { [string]: number } = { methane = 0.2, hcn = 0.2, ammonia = 0.1 }
for gas, expected in expected_gas do
    local entry = charge.contents[gas]
    local retained = if entry ~= nil then entry.gas or 0 else 0
    local delivered = outlet[gas] or 0
    assert(delivered > 0, gas .. " leaves in the same outlet stream")
    assert(math.abs(delivered + retained - expected) < 1e-4, "balanced " .. gas .. " yield")
end

ui_controls.script_action(operator, "take_pellets")
t.run_ticks(3)
assert(t.item_at(3, 1, "resin_pellet") ~= nil and solid("polymer_resin") < 1e-4, "one pellet pressed")
ui_controls.script_action(operator, "rake")
t.run_seconds(2)
assert((assert(t.contents(cup)).carbon or 0) == 0, "the rake waits for the switch")
assert(furnace().state == "errored", "pressing a pellet does not clear the crust")
ui_controls.toggle(operator, "on")
t.run_seconds(1)
ui_controls.script_action(operator, "rake")
t.run_seconds(1)
assert(math.abs(assert(t.contents(cup)).carbon - 5) < 1e-4, "the rake recovers the crust")
assert(solid("carbon") < 1e-4 and panel().hot_spot_k == 0, "the clean bed has no hot spots")
ui_controls.toggle(operator, "on")
t.run_seconds(20)
assert((assert(t.contents(cup)).tholin_slurry or 0) < 1e-4, "restart finishes the cup")
assert(solid("polymer_resin") >= 0.0499, "the clean bed produces resin again")
expect_dial("naphtha", 1000, 1150, 1100)
assert(#t.script_errors() == 0, "the slurry run completed without script errors")
