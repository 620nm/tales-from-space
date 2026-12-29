local clock = require("@helpers/clock")
local composition = require("@helpers/composition")
local conduit_matter = require("@helpers/conduit_matter")
local ui_controls = require("@helpers/ui_controls")
local scrubber_window = require("@helpers/scrubber_window")

-- IDENTITY: nitrous oxide, made on a bench and poured out of a map,
-- and there is only ONE of it.
--
-- This is the spec the whole milestone is for. tg carries nitrous
-- oxide twice: `/datum/gas/nitrous_oxide` lives in the air and is what
-- an atmos scrubber, a canister and a crewman's lungs deal with, and
-- `/datum/reagent/nitrous_oxide` lives in a beaker and is what
-- chemistry makes -- and the two never meet. A chemist who synthesized
-- a bottle of the reagent could not put it in a canister, could not
-- point a scrubber at it, and could not gas a room with it; a mapper
-- who filled a chamber with the gas could not hand a drop of it to the
-- pharmacy. They are two ids with one name.
--
-- Here they are one id. The bench route below makes `n2o` out of
-- ammonia and oxygen (reactions/nitrous_oxide.luau), the map route
-- pours `n2o` out of an air preset (the same grammar
-- tests/maps/tank_row.ron uses for its tank row), and every surface that
-- reads either of them reads the same
-- registry row: the vessel window, the examine pane, the gas
-- analyzer's printout, the canister's gauge, the scrubber's filter
-- roster, and a body's lungs.
--
-- WHAT A BENCH BOTTLE CANNOT DO, stated rather than hidden. Nothing a
-- player can do moves gas OUT of a sealed vessel: the bottle's valve
-- gesture (items/bottle.luau) draws gas from a fixture into the
-- bottle, and pouring and tipping take the condensed phases only. So
-- the bench route is read where a bench bottle can be read -- its
-- window and its examine pane -- and the machine-side surfaces are
-- read off the map route. The claim is that both name the same thing,
-- which is exactly what a translator between two ids could never make
-- true.

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

local function has_text(lines: { string }, needle: string): string?
    for _, line in ipairs(lines) do
        if string.find(line, needle, 1, true) ~= nil then
            return line
        end
    end
    return nil
end

-- ---------------------------------------------------------------
-- ONE: THE BENCH ROUTE.
--
-- tg's own recipe, balanced as molecules: 2 NH3 + 2 O2 -> N2O + 3 H2O
-- (reactions/nitrous_oxide.luau, 525/550/575/600 K, oxygen gate 100
-- kPa). The oxygen comes off a canister because it left the dispenser
-- shelf when the twins were folded, and the ammonia is liquid under
-- the bottle's own lid -- which is the shape gas_fill_test.luau covers
-- in full. What is asserted HERE is only what comes out with the
-- lid still on: a vessel window and an examine pane, both naming one
-- substance.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "chem bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#o.a.g#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            items: [(2, 3, "bottle")],
            machines: [(1, 2, "chem_dispenser")],
            structures: [(3, 2, "chem_heater"), (2, 2, "player_spawn"), (2, 1, "canister"), (3, 1, "apn")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0
)

t.set_environment({ sink_k = 293.15, insolation = 0.0 })
local chemist = t.join()
t.tick()

-- One breath cycle, 8 s (lunatic_core::BREATH_PERIOD). Read here and
-- not at the top: the rate exists only once a world is booted.
local BREATH = clock.deadline_ticks(8)

local dispenser = assert(t.target_at(chemist, 1, 2), "the target is visible")
local heater = assert(t.target_at(chemist, 3, 2), "the target is visible")
local supply = assert(t.target_at(chemist, 2, 1), "the target is visible")
local jar = assert(t.target_at(chemist, 2, 3, "bottle"), "the target is visible")
assert(dispenser ~= nil and heater ~= nil and supply ~= nil and jar ~= nil, "the bench is set")

-- Twenty atmospheres of oxygen on the line: a quarter of what a supply
-- bottle ships holding, and the only place the recipe's gas share can
-- come from (docs/BENCH.md 4).
assert(t.charge({ x = 2, y = 1 }, "o2", 2000.0), "the line is charged")
t.run_seconds(2)

t.click(chemist, 2, 3, jar)
t.run_ticks(2)
assert(t.hands(chemist).held == "bottle", "the bottle is in hand")
t.click(chemist, 2, 1, supply)
t.run_ticks(4)
local charge = assert(assert(t.vessel(jar)).contents.o2.gas, "the bottle holds oxygen gas")
assert(charge > 0.0, "and it came away with oxygen: " .. charge .. " mol")

-- A mole of ammonia, which condenses under the lid the moment it is
-- in there and is the LIQUID phase the recipe names.
t.click(chemist, 1, 2, dispenser)
t.tick()
t.click(chemist, 1, 2, dispenser)
t.tick()
ui_controls.set(chemist, "amount", 1.0)
t.run_ticks(2)
ui_controls.toggle(chemist, "dispense", "ammonia")
t.run_ticks(4)
ui_controls.toggle(chemist, "eject")
t.run_ticks(2)

t.click(chemist, 3, 2, heater)
t.tick()
t.click(chemist, 3, 2, heater)
t.tick()
ui_controls.set(chemist, "temperature", 530)
t.run_ticks(2)
if ui_controls.record(ui_controls.state(chemist).data).on ~= true then
    ui_controls.toggle(chemist, "on")
    t.run_ticks(2)
end
assert(ui_controls.record(ui_controls.state(chemist).data).on == true, "the element is on")
t.run_seconds(600)

local made = assert(t.vessel(jar)).contents.n2o
assert(
    made ~= nil and (made.gas or 0.0) > 1e-6,
    "the bench made nitrous oxide: " .. tostring(made and made.gas)
)
local BENCH_MADE = assert(made.gas, "the bench made nitrous gas")
assert(assert(t.vessel(jar)).contents.ammonia ~= nil, "out of the liquid ammonia the recipe names")

-- ...and the VESSEL WINDOW names it. `t.vessel` is `ctx.vessel` off
-- the same backend, which is what the chem panel itemizes for anybody
-- standing at the bench, and the key it itemizes under is the registry
-- id -- so there is no second nitrous oxide for a window to have to
-- choose between.
assert(assert(t.vessel(jar)).contents.n2o.gas == BENCH_MADE, "keyed as `n2o` and nothing else")

-- ...and so does the examine pane, in the substance file's own words
-- (sim/examine.rs, `matter_lines`; substances/n2o.luau, `name`).
ui_controls.toggle(chemist, "on")
t.run_ticks(2)
ui_controls.toggle(chemist, "eject")
t.run_ticks(2)
assert(t.hands(chemist).held == "bottle", "the bottle comes back out")
local look = t.examine_held(chemist)
assert(look ~= nil, "a crewman can look at what is in their hand")
assert(
    has_text(look.lines, "nitrous oxide") ~= nil,
    "and the pane calls it by its name: " .. table.concat(look.lines, " / ")
)

-- ---------------------------------------------------------------
-- TWO: THE MAP ROUTE, AND THE FOUR MACHINE-SIDE SURFACES.
--
-- The same id, arriving the other way: an air preset naming `n2o`,
-- which is exactly what the tank-row fixture says.
-- Every reading below is a machine or a body reading the gas, and none
-- of them has to be told which nitrous oxide is meant.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "the sleeping chamber",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'r': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "########",
                "#..r..##",
                "#ag...##",
                "########",
            ],
            items: [(4, 1, "analyzer"), (4, 2, "oxygen_tank")],
            painted: [
                (1, 1, "sleeping_chamber"), (2, 1, "sleeping_chamber"), (3, 1, "sleeping_chamber"),
                (4, 1, "sleeping_chamber"), (5, 1, "sleeping_chamber"),
                (1, 2, "sleeping_chamber"), (2, 2, "sleeping_chamber"), (3, 2, "sleeping_chamber"),
                (4, 2, "sleeping_chamber"), (5, 2, "sleeping_chamber"),
            ],
            // The waste main under the east wall, so what the scrubber takes
            // has somewhere to go that is not the room.
            conduits: [
                (x: 6, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 6, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (4, 1, "player_spawn"),
                (4, 2, "player_spawn"),
                (5, 1, "canister", { "blend": "n2o_23000kpa" }),
                (5, 2, "air_scrubber", "off", { "whole_air": false, "rate_lps": 200.0, "floor_kpa": 0.0 }),
                (1, 2, "apn"),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],
    blends: {
        // The tank-row fixture's recipe, to the digit: a tank of it at
        // 23 MPa, spread over a canister's two cubic meters.
        "n2o_23000kpa": (rows: [("n2o", 9436.868804259688)], temperature_k: 293.15, amount: per_m3),
        // ...and the chamber a mapper fills on purpose
        // (substances/n2o.luau). One atmosphere of it and nothing
        // else: 101.325 kPa over a cubic meter at T20C is 41.57 mol.
        "sleeping_chamber": (rows: [("n2o", 41.57)], temperature_k: 293.15, amount: per_m3),
    },

)]==],
    0
)

t.set_environment({ sink_k = 293.15, insolation = 0.0 })
local reader = t.join("engineer")
local diver = t.join("engineer")
t.run_ticks(2)

local can = assert(t.target_at(reader, 5, 1), "the target is visible")
local scrubber = assert(t.target_at(diver, 5, 2, "air_scrubber"), "the target is visible")
assert(can ~= nil and scrubber ~= nil, "the chamber is set")

local ROOM = {}
for x = 1, 5 do
    for y = 1, 2 do
        ROOM[#ROOM + 1] = { x, y }
    end
end

local function room(key: string)
    local n = 0.0
    for _, tile in ipairs(ROOM) do
        local gases = t.room_gas(tile[1], tile[2])
        n = n + ((gases and gases[key]) or 0.0)
    end
    return n
end

local function pipe(key: string)
    local held = conduit_matter.gas(6, 1, "l2")
    return (held and held[key]) or 0.0
end

-- ...and the third place a mole of this can be: INSIDE SOMEBODY. Lungs
-- are a driven vessel (docs/BIOLOGY.md, `matter/vessel/bellows.rs`) --
-- several liters of the room, held, and cycled a stroke at a time --
-- so a crewman standing in a chamber that is being scrubbed is
-- carrying a share of what left the air. The books below weigh him,
-- because "not lost" has to mean not lost anywhere.
local function lungs(key: string)
    local n = 0.0
    for _, who in ipairs({ reader, diver }) do
        local seated = assert(t.sockets(who)).lungs.seated
        local held = seated and t.vessel(seated)
        local rows = held and held.contents[key]
        n = n + ((rows and rows.gas) or 0.0)
    end
    return n
end

-- SURFACE 1 -- THE CANISTER. The gauge and the itemized contents are
-- the same reading a beaker gives, because a canister IS a beaker with
-- a thicker wall (docs/CHEMISTRY.md 1).
local bottle = assert(t.vessel(can), "the vessel has a reading")
assert(bottle.contents.n2o ~= nil, "the canister is holding `n2o`")
assert(bottle.contents.n2o.gas ~= nil, "the canister holds nitrous gas")
assert(bottle.contents.n2o.gas > 1000.0, "and a lot of it: " .. bottle.contents.n2o.gas .. " mol")
near(
    assert(t.vessel_at(5, 1, "canister")).pressure_kpa,
    bottle.pressure_kpa,
    1e-9,
    "the tile's gauge and the vessel reading are one number"
)
local MAPPED = bottle.contents.n2o.gas

-- SURFACE 2 -- THE ANALYZER, which prints the registry's display name
-- and no table of its own (items/analyzer.luau deleted the one it used
-- to carry). The same three words the examine pane used on the bench
-- bottle, on a completely different route in.
t.click(reader, 4, 1, assert(t.target_at(reader, 4, 1, "analyzer")))
t.run_ticks(2)
assert(t.hands(reader).held == "analyzer", "the analyzer is in hand")
t.messages(reader)
t.click(reader, 5, 1, can)
t.run_ticks(2)
assert(#t.messages(reader) == 0, "the analyzer does not spam chat")
local can_doc = ui_controls.record(assert(t.ui(reader, "analyzer"), "analyzer modal opened for canister"))
local can_data = ui_controls.record(can_doc.data)
assert(can_data.kind == "analyzer", "it read the canister in its analyzer modal")
local can_matter = ui_controls.record(can_data.matter)
local can_gas = ui_controls.rows(can_matter.states)[1]
assert(can_gas ~= nil and can_gas.phase == "gas", "canister holds gas")
local can_rows = ui_controls.rows(can_gas.rows)
assert(#can_rows == 1, "the whole of what is in there is the one substance")
assert(can_rows[1].name == "nitrous oxide", "and named it: " .. tostring(can_rows[1].name))
assert(
    math.abs((can_rows[1].measure :: number) - (can_gas.measure :: number)) < 0.1,
    "the whole of what is in there is the one substance: " .. tostring(can_rows[1].measure)
)

-- ...and the chamber the same map PAINTED, which is the other half of
-- the map route: one atmosphere of `n2o` over every tile and nothing
-- else in the air at all (substances/n2o.luau: "a chamber a mapper
-- fills on purpose").
local loose = room("n2o")
assert(loose > 400.0, "the chamber is standing in it: " .. loose .. " mol")
near(room("o2"), 0.0, 1e-9, "and there is no oxygen in here whatsoever")
assert(
    assert(t.room_pressure(2, 2)) > 95.0,
    "at an ordinary pressure, which is what makes it a trap rather than a vacuum: "
        .. assert(t.room_pressure(2, 2))
        .. " kPa"
)
local LOADED = loose + MAPPED

-- The analyzer over a TILE of it reports the same three words it
-- reported over the canister. The air in the room and the gas in the
-- bottle are one substance answering one readout, through the same
-- `sim.matter_block` (items/analyzer.luau reads a machine and a turf
-- through one modal and inspection receipt).
t.messages(reader)
composition.click_deck(reader, 3, 1)
t.run_ticks(2)
assert(#t.messages(reader) == 0, "air reading does not spam chat")
local air_doc = ui_controls.record(assert(t.ui(reader, "analyzer"), "analyzer modal opened for air"))
local air_data = ui_controls.record(air_doc.data)
assert(air_data.kind == "analyzer" and air_data.target_kind == "room", "it read the air")
local air_matter = ui_controls.record(air_data.matter)
local air_gas = ui_controls.rows(air_matter.states)[1]
assert(air_gas ~= nil and air_gas.phase == "gas", "room holds gas")
local air_rows = ui_controls.rows(air_gas.rows)
assert(#air_rows == 1, "and it is the whole of what a crewman in here is breathing")
assert(air_rows[1].name == "nitrous oxide", "and named it the same way: " .. tostring(air_rows[1].name))
assert(
    math.abs((air_rows[1].measure :: number) - (air_gas.measure :: number)) < 0.1,
    "and it is the whole of what a crewman in here is breathing: " .. tostring(air_rows[1].measure)
)

-- SURFACE 3 -- A PAIR OF LUNGS. Two crewmen, differing in one thing:
-- one of them opened a tank.
--
-- WHAT A BODY KEEPS of it is NOTHING, and that is the substance file
-- talking rather than a gap in this spec: substances/n2o.luau authors
-- no `inhale`, because tg's sleeping agent puts a mob under and this
-- engine has no unconsciousness that is not crit yet. So the harm is
-- DISPLACEMENT -- a chamber holding one atmosphere of one gas has no
-- oxygen in it at all -- and the blood stays clean. Both halves are
-- the same registry row answering two questions (sim/breathing.rs,
-- `absorb_breath`).
--
-- The scrubber stays SWITCHED OFF for this: a machine drawing two
-- hundred liters a second out of one tile is a wind, and a spec about
-- breathing should not be a spec about being blown across a room.
assert(t.worn(diver).mask == "breath_mask", "the shift starts with apparatus on")
t.click(diver, 4, 2, assert(t.target_at(diver, 4, 2, "oxygen_tank")))
t.run_ticks(2)
assert(t.hands(diver).held == "oxygen_tank", "the tank is in hand")
t.use_self(diver)
t.run_ticks(2)
local supply_open = t.vitals(diver)
assert(supply_open ~= nil and supply_open.tank ~= nil, "and the valve is open")

for _ = 1, 8 do
    t.run_ticks(BREATH)
end
assert(
    ui_controls.number(t.health(reader).oxy) > 10,
    "the one breathing the chamber is drowning in it: " .. ui_controls.number(t.health(reader).oxy)
)
assert(
    (t.circulation(reader).n2o or 0) == 0,
    "and keeping none of it, because the file authors no `inhale`"
)
assert(
    ui_controls.number(t.health(diver).oxy) == 0,
    "the one on a tank is fine: " .. ui_controls.number(t.health(diver).oxy)
)
assert((t.circulation(diver).n2o or 0) == 0, "and keeps none of it either")

-- SURFACE 4 -- THE SCRUBBER, and the roster it offers. The roster is
-- every substance the registry models a gas phase for
-- (the window's `filter` property), so a machine that could once be
-- pointed at oxygen and nitrogen and nothing else can be pointed at
-- this. ONE entry, because there is one substance -- a pack carrying
-- an atmos `n2o` beside a chemistry one would put two rows on this
-- panel and give an engineer a choice nobody can make correctly.
--
-- THE DIVER WORKS IT, and that is not staging: the crewman who opened
-- a tank is the crewman who can still cross the room and press a
-- switch.
t.click(diver, 5, 2, scrubber)
t.tick()
local offers = 0
for _, key in ipairs(scrubber_window.row(diver, "filter").options) do
    if key == "n2o" then
        offers = offers + 1
    end
end
local sleepy_on = table.find(scrubber_window.value(diver, "filter"), "n2o") ~= nil
assert(offers == 1, "the roster offers nitrous oxide exactly once: " .. offers)
assert(sleepy_on == false, "and starts unselected")

-- ...and it WORKS on it, which is the difference between a roster
-- entry and a working machine. What is asserted is MOLES ACROSS A
-- BOUNDARY rather than an empty chamber: this main is a dead end, two
-- lengths of commissioned pipe, so the machine works until the run is
-- at the room's own pressure and then stops -- which is correct, and
-- is what a real station answers with a plant at the far end.
local before_room = room("n2o")
local before_pipe = pipe("n2o")
local before_lungs = lungs("n2o")
scrubber_window.press(diver, "filter", "n2o")
t.run_ticks(2)
scrubber_window.press(diver, "on")
t.run_seconds(120)

local moved = before_room - room("n2o")
assert(moved > 0.5, "the scrubber cleared it out of the air: " .. moved .. " mol")
local landed = (pipe("n2o") - before_pipe) + (lungs("n2o") - before_lungs)
near(
    landed,
    moved,
    1e-6,
    "and every mole of it is in the waste main or in a pair of lungs, "
        .. "not lost: "
        .. landed
        .. " vs "
        .. moved
)

-- ---------------------------------------------------------------
-- THREE: ONE ID, SAID ONCE.
--
-- Both routes ended up keyed `n2o`; both were named "nitrous oxide" by
-- a readout that got the word out of the registry rather than out of a
-- table of its own; and no surface anywhere had to ask which of two
-- nitrous oxides it was looking at, because there is one.
-- ---------------------------------------------------------------
assert(BENCH_MADE > 0.0 and MAPPED > 0.0, "both routes put some there")
assert(assert(t.room_gas(2, 2)).n2o ~= nil, "the room reads the same key the bench bottle did")

-- ...and the books. Every mole in this chamber came out of the map's
-- own presets and went where a machine put it: the room, the main, or
-- the canister it started in. Nothing reacts with it, nothing
-- metabolizes it, and nothing on this station mints it.
--
-- A millionth of a mole of slack against the fourteen thousand this
-- chamber holds -- a relative 1e-10, which is float summation over a
-- hundred thousand transfers and not a leak.
local closed = t.matter_totals()
near(
    closed.substances.n2o,
    LOADED,
    1e-6,
    "not one mole of it was made or lost: " .. closed.substances.n2o .. " vs " .. LOADED
)
