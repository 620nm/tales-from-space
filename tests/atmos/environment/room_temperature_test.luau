local conduit_matter = require("@helpers/conduit_matter")
local composition = require("@helpers/composition")
local atmos_cell = require("@helpers/atmos_cell")
-- How hot the air in a ROOM is, and what happens to that when somebody
-- lets a hot pipe into it.
--
-- WHAT IS READABLE HERE, because it shapes every assertion below. A run
-- of pipe hands out three numbers, and `conduit_matter.energy` is the conserved
-- one -- which is why the thermal machines can be weighed directly
-- (thermal_devices_test.luau). A ROOM hands out `t.room_pressure` and
-- `t.room_gas`, and NEITHER is temperature. The one thermometer a
-- crewman can put on the air is the analyzer, which prints the
-- temperature in both scales rounded to a hundredth (tg's `atmos_scan`,
-- gas_analyzer.dm:185-230). That line, parsed, is the instrument this
-- file is built on, and 0.01 K is the finest claim it can make.
--
-- Room ENERGY is not exposed at all, so the books here are
-- reconstructed rather than read: the molar heat capacity comes off the
-- RUN's own three numbers (E / nT), the run and the room are SHOWN to
-- be the same 21/79 mixture so one capacity serves both, and the room's
-- joules follow from its moles and its thermometer. That reconstruction
-- is only as honest as the composition check, which is why the check is
-- made explicitly and not assumed.
--
-- A room's book has a THIRD column, and it is the big one: the deck.
-- `t.deck(x, y)` reads the solid mass a tile stands on -- its floor plus
-- its share of the walls beside it -- which outweighs the air over it by
-- two orders of magnitude and therefore decides where a warmed room
-- settles (docs/MATTER-WORLD.md §3). Air alone has not been the whole of a
-- room since that landed, and a spec that counted only the air would
-- read a warm floor as a leak.
--
-- The gradient itself is scaffolding: `t.foul_room` deposits at T20C by
-- construction and `conduit_matter.heat` is the only heat source a spec has
-- until a burn chamber exists. Both are preconditions, never assertions.
--
-- AND THERE IS A FOURTH COLUMN, outside the room entirely: the sky. A
-- deck is a slab with a face over it and a face under it, and both look
-- at space, so every tile of every room radiates whether or not anybody
-- opened a door (docs/MATTER-WORLD.md §3 step 5d). Where the station is
-- parked -- how cold the sink is and whether a star is shining on it --
-- is rolled once per shift off the game mode (docs/gamemodes/skies.md), which
-- is why the blocks below that want a room to sit still say so with
-- `t.set_environment`: a sink at the station's own temperature radiates
-- back exactly what the hull emits, so the sky goes quiet by PHYSICS
-- rather than by a bypass flag. The two blocks at the end take the flag
-- off and weigh what the sky does.

-- NOBODY IN HERE IS BREATHING. A crewman with lungs is a chemical
-- plant standing in the room: his lungs are a driven vessel that holds
-- several liters of the air inside itself and turns what it takes in
-- into something else (docs/BIOLOGY.md, `matter/vessel/bellows.rs`). That
-- is a source and a sink, and the books below are the ATMOSPHERICS
-- engine's -- so the crew are switched off as scaffolding, the same
-- standing `t.set_health` has.
local ui_controls = require("@helpers/ui_controls")

t.set_round_flag("lunatic/tfs:breathing", false)

local T20C = 293.15
local R_GAS = 8.314
-- One tile's volume in liters: a 3 m3 cell (tests/helpers/atmos_cell.luau).
local TILE_L = 1000.0 * atmos_cell.CELL_VOLUME_M3
-- Stefan-Boltzmann, W/(m^2 K^4). Not a tg number: tg has no radiation.
local SIGMA = 5.670374419e-8

-- What bodies have given the air so far, net, as the engine books it.
local function body_heat_j(): number
    local given = 0
    for _, row in t.ledger_rows("body_heat_exchanged") do
        given -= ui_controls.number(row.heat_j)
    end
    return given
end

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

local function total(x, y)
    local sum = 0.0
    for _, moles in pairs(t.room_gas(x, y) or {}) do
        sum = sum + moles
    end
    return sum
end

local function pipe_total(x, y)
    local sum = 0.0
    for _, moles in pairs(conduit_matter.gas(x, y) or {}) do
        sum = sum + moles
    end
    return sum
end

local function room_moles(tiles: { { number } })
    local sum = 0.0
    for _, tile in ipairs(tiles) do
        sum = sum + total(tile[1], tile[2])
    end
    return sum
end

-- The deck under a set of tiles: what it holds, and what it would take
-- to warm it a kelvin. Every deck is finite and readable, plating
-- included -- it is the hull plate, massed as the slab it is
-- (docs/MATTER-WORLD.md §5) -- but the maps in this file are laid in floor
-- so that one deck capacity serves every tile in the arithmetic.
local function deck_energy(tiles: { { number } })
    local sum = 0.0
    for _, tile in ipairs(tiles) do
        local deck = t.deck(tile[1], tile[2])
        assert(deck, "every floor tile stands on something: " .. tile[1] .. "," .. tile[2])
        sum = sum + deck.energy
    end
    return sum
end

local function deck_capacity(tiles: { { number } })
    local sum = 0.0
    for _, tile in ipairs(tiles) do
        sum = sum + assert(t.deck(tile[1], tile[2])).capacity
    end
    return sum
end

-- The thermometer. Point the analyzer at the deck under your own boots
-- and read the temperature line off what it said. A tile of floor
-- with no run buried in it is the AIR (analyzer.luau dispatches to the
-- pipe first where there is one), which is what makes this a room
-- reading rather than a pipe reading.
local function analyzed(p, x, y)
    local _ = t.messages(p)
    composition.click_deck(p, x, y)
    t.run_ticks(2)
    local doc = ui_controls.record(assert(t.ui(p, "analyzer"), "the analyzer modal opened"))
    local data = ui_controls.record(doc.data)
    assert(data.kind == "analyzer" and data.target_kind == "room", "the analyzer read the AIR over " .. x .. "," .. y .. ", not a pipe")
    local matter = ui_controls.record(data.matter)
    local temp_k = matter.temperature_k
    assert(type(temp_k) == "number", "and reported a temperature for it")
    return temp_k
end

-- ---------------------------------------------------------------
-- A SEALED ROOM HOLDS ITS TEMPERATURE, AND FOULING IT DOES NOT HEAT IT.
--
-- The negative first, and it is doing two jobs. One: nothing INSIDE
-- this engine warms or cools a room on its own. The deck under it is
-- real and it is heavy, but it opens at the same room temperature the
-- air does, and conduction with no gradient is nothing; there is no
-- boundary cell to drain to on a fully walled map, and nothing to react
-- with. The one thing outside is the sky, and it is silenced the only
-- honest way there is: `t.set_environment` parks this station under a
-- sink at its own temperature, so the hull absorbs exactly what it
-- radiates and the net is zero by Stefan-Boltzmann rather than by a
-- switch. Six tiles of standard air left alone for two minutes then
-- read the same number, to the hundredth, that they opened at -- and so
-- does their deck.
--
-- Two: it pins what `t.foul_room` is. Ten moles of carbon dioxide
-- arrive AT ROOM TEMPERATURE -- the scaffolding adds substance, never a
-- gradient -- so the pressure climbs and the thermometer does not move.
-- Anything later in this file that wants hot gas has to get it from a
-- pipe, and this is why.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "sealed room",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#..g#",
                "#####",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [(2, 2, "analyzer")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7
)

t.set_environment({ sink_k = T20C, insolation = 0 })

local p = t.join()
t.tick()
t.click(p, 2, 2, assert(t.target_at(p, 2, 2, "analyzer")))
t.run_ticks(2)
assert(t.hands(p).held == "analyzer", "analyzer in hand")

local SEALED = {}
for x = 1, 3 do
    for y = 1, 2 do
        SEALED[#SEALED + 1] = { x, y }
    end
end

local opening = analyzed(p, 2, 2)
near(opening, T20C, 0.005, "a station opens at room temperature")
local held_0 = room_moles(SEALED)
local kpa_0 = assert(t.room_pressure(2, 2))
local deck_0 = deck_energy(SEALED)
near(assert(t.deck(2, 2)).temperature, T20C, 1e-9, "the deck opens at room temperature too")

t.run_seconds(120)
local later = analyzed(p, 2, 2)
-- The one body in the room warms it: 10 W at rest
-- (content/lib/medical/body_heat.luau) into six tiles of air.
assert(later > opening and later - opening < 0.6, "two minutes of one body's warmth: " .. later)
assert(room_moles(SEALED) == held_0, "not a mole moved out of the room either")
local body_gave = body_heat_j()
assert(
    deck_energy(SEALED) - deck_0 <= body_gave,
    "and the deck gained no more than the body gave: " .. body_gave .. " J"
)

t.foul_room(2, 2, "co2", 10.0)
t.run_seconds(20)
local fouled = analyzed(p, 2, 2)
near(room_moles(SEALED), held_0 + 10.0, 1e-6, "ten moles of carbon dioxide went in")
-- Ten moles into 6 cells of 3 m3 is a third of the rise the same ten moles
-- gave 6 cells of 1 m3 (3.0 kPa there, 1.0 kPa here; measured 1.35 kPa).
assert(
    assert(t.room_pressure(2, 2)) > kpa_0 + 3.0 / atmos_cell.CELL_VOLUME_M3,
    "the room is over-pressured for it: " .. kpa_0 .. " -> " .. assert(t.room_pressure(2, 2))
)
assert(
    fouled - later < 0.2,
    "AND IT IS NO WARMER: fouling deposits at room temperature, so the "
        .. "scaffolding cannot be mistaken for a heater ("
        .. later
        .. " -> "
        .. fouled
        .. ")"
)

-- ---------------------------------------------------------------
-- HOT GAS ENTERING A COOLER ROOM BLENDS BY ENERGY.
--
-- A four-tile room with an air injector standing in the corner of it,
-- and the run behind that injector buried under six tiles of hull where
-- no room can reach it. The injector is the machine for this because it
-- has no setpoint and no ceiling (air_injector.luau): switched on it
-- empties its own run into the room it faces, so the whole charge --
-- every mole and every joule of it -- ends up on the crew's side of the
-- nozzle and there is nothing left behind to argue about.
--
-- The claim is what the thermometer reads afterwards. Not the hot gas's
-- temperature: the room did not become the pipe. Not the average of the
-- two temperatures either, which is the answer that FEELS right. Not
-- even the blend of the two bodies of GAS, which is the answer that was
-- right before the deck existed and is now wrong by seventy kelvin.
-- What comes out is the blend the whole book says -- air plus deck --
-- and the deck is a hundred and seventy times the air, so a glowing
-- run emptied into a small room moves the thermometer by less than a
-- degree. That is the shape of a station: a lot of steel and not much
-- air, and it is the steel that decides.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "hot injection",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "##########",
                "#..#######",
                "#ag#######",
                "##########",
            ],
            items: [(1, 2, "analyzer")],
            conduits: [
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 7, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [(1, 2, "player_spawn"), (2, 1, "air_injector"), (1, 2, "apn")],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
    ],

)]==],
    7
)

-- Inert sky again, and for the same reason: this block weighs an energy
-- book to four hundred joules over three and a half minutes, and a hull
-- radiating into real space would take a hundred times that out of it.
-- What the sky does is weighed at the end of the file, on its own.
t.set_environment({ sink_k = T20C, insolation = 0 })

local q = t.join()
t.tick()
local ROOM = { { 1, 1 }, { 2, 1 }, { 1, 2 }, { 2, 2 } }

assert(assert(t.structure_at(2, 1)).id == "air_injector", "an injector in the corner")
assert(assert(t.structure_at(2, 1)).state == "off", "off out of the crate")
assert(composition.matches(4, 1, { "station_base", "wall" }), "its run is buried under the hull")
assert(t.room_pressure(4, 1) == nil, "where there is no room for it to be part of")

-- ---- the one molar energy line, taken off the run ----
--
-- A mole of this air holds e(T) = cv*T + b: cv is the run's measured
-- capacity per mole, and b the offset the gases' phase diagrams put on
-- their gas rows, which is what is left of E / n (the engine's
-- docs/matter/registry.md). The line is only allowed to speak for the
-- ROOM as well if the two bodies of gas are the same admixture. They
-- are, and it is checked rather than assumed: both are tg's standard
-- 21/79, so one molar line serves the whole book.
local n_pipe_0 = pipe_total(5, 1)
local cv = conduit_matter.capacity(5, 1) / n_pipe_0
local offset = assert(conduit_matter.energy(5, 1)) / n_pipe_0
    - cv * assert(conduit_matter.temperature(5, 1))
local function molar_energy(kelvin: number): number
    return cv * kelvin + offset
end
assert(cv > 1.0, "the run's molar heat capacity is readable: " .. cv)
near(assert(conduit_matter.temperature(5, 1)), T20C, 0.01, "and it opens at room temperature")

local n_room_0 = room_moles(ROOM)
local function o2_share(gas: { [string]: number }?, n: number)
    return assert(gas).o2 / n
end
near(
    o2_share(conduit_matter.gas(5, 1), n_pipe_0),
    o2_share(t.room_gas(1, 2), total(1, 2)),
    1e-9,
    "the run and the room are the SAME admixture, so one capacity serves both"
)

-- ---- the third column ----
local c_air_0 = n_room_0 * cv
local c_deck = deck_capacity(ROOM)
local deck_e0 = deck_energy(ROOM)
-- The deck is per floor tile and the air per cubic meter, so a tile
-- CELL_VOLUME_M3 tall holds that many times the air over the same deck: the
-- 100x lead a 1 m3 cell has (174x measured) is 100 / CELL_VOLUME_M3 here
-- (58x measured).
assert(
    c_deck > c_air_0 * 100.0 / atmos_cell.CELL_VOLUME_M3,
    "the deck outweighs the air it holds up: "
        .. c_deck
        .. " vs "
        .. c_air_0
)

-- ---- the gradient ----
conduit_matter.heat(5, 1, 300000.0)
t.tick()
local hot_k = assert(conduit_matter.temperature(5, 1))
local pipe_e0 = assert(conduit_matter.energy(5, 1))
local energy_0 = pipe_e0 + n_room_0 * molar_energy(T20C) + deck_e0
-- The book's fourth column: what leaves through the hull. The sky here
-- is at the station's OPENING temperature, so it is inert until the
-- injector warms the room past it -- and from that moment a warmed deck
-- radiates, a few kilojoules of it over the minutes below. That is
-- physics rather than a leak, and `t.space_radiated` is where it is
-- booked, so the book closes on four columns instead of three.
local radiated_0 = t.space_radiated()
-- And a fifth for the crewman, who warms the room he stands in.
local bodies_0 = body_heat_j()
assert(hot_k > 800.0, "the run is glowing: " .. hot_k)
near(pipe_total(5, 1), n_pipe_0, 1e-9, "and heating it moved no moles at all")
assert(
    n_room_0 > n_pipe_0 * 5.0,
    "the room outweighs the run six to one: " .. n_room_0 .. " vs " .. n_pipe_0
)

-- ---- open the nozzle ----
--
-- The analyzer moves to the off hand: an item in the working hand is
-- the item, not an interface, so the panel is opened bare-handed and
-- the instrument is picked back up afterwards.
t.click(q, 1, 2, assert(t.target_at(q, 1, 2, "analyzer")))
t.run_ticks(2)
t.swap_hands(q)
t.click(q, 2, 1, assert(t.target_at(q, 2, 1, "air_injector")))
t.tick()
assert(
    ui_controls.live(ui_controls.state(q)).rate_lps ~= nil,
    "the injector's dial is a volume rate"
)
ui_controls.set(q, "rate_lps", 200)
ui_controls.toggle(q, "on")
t.run_ticks(2)
assert(assert(t.structure_at(2, 1)).state == "injecting", "and it is running")

t.run_seconds(30)
assert(
    pipe_total(5, 1) < n_pipe_0 * 1e-6,
    "the run is spent -- an injector has no notion of enough: " .. pipe_total(5, 1)
)
-- Plus the settling sweep's register: an injector that has emptied a run
-- into a room leaves the last micromoles of it spread under the floor
-- the share chases, and the sweep books those off the deck (lunatic
-- docs/MATTER-WORLD.md §3 step 8). Still accounted for, which is the
-- claim being made.
near(
    room_moles(ROOM) + t.nullified_moles(),
    n_room_0 + n_pipe_0,
    1e-6,
    "every mole of it is in the room"
)

-- And then let it stand. Conduction into the deck stops at half a
-- kelvin of disagreement (tg's MINIMUM_TEMPERATURE_DELTA_TO_CONSIDER,
-- atmos_core.dm:110), so "settled" here means air and deck within that
-- of each other, which takes a couple of minutes at floor conductivity.
t.run_seconds(180)

-- ---- what the thermometer says ----
t.swap_hands(q)
local px, py = 1, 1
local blended = analyzed(q, px, py)
local n_room_1 = room_moles(ROOM)
local air_1 = n_room_1 * molar_energy(blended)
local deck_1 = deck_energy(ROOM)

assert(
    assert(conduit_matter.energy(5, 1)) < pipe_e0 * 1e-6,
    "the run kept nothing back: " .. assert(conduit_matter.energy(5, 1))
)
local radiated_1 = t.space_radiated() - radiated_0
assert(radiated_1 > 0.0, "the warmed hull did radiate: " .. radiated_1)
near(
    air_1 + deck_1 + radiated_1,
    energy_0 + body_heat_j() - bodies_0,
    400.0,
    "THE BLEND IS THE ENERGY BOOK, and the book has five columns: what "
        .. "the run and the body gave up is in the air, the deck and the sky between "
        .. "them, and no joule was minted on the way in"
)
near(
    blended,
    (energy_0 - n_room_1 * offset) / (n_room_1 * cv + c_deck),
    0.6,
    "and the thermometer reads the whole book, not the air's half of it"
)
-- Where it went. The air's share is what it took to WARM the air --
-- not the joules the injected moles walked in with, which were never
-- the room's to gain. Both warm by the same few kelvin, so the deck's
-- share over the air's is the capacity lead above, and the 50x floor
-- falls by CELL_VOLUME_M3 with it.
assert(
    deck_1 - deck_e0 > n_room_1 * cv * (blended - T20C) * 50.0 / atmos_cell.CELL_VOLUME_M3,
    "the deck took nearly all of it: " .. (deck_1 - deck_e0) .. " J into the steel"
)

-- What the air ALONE would have said, which is the answer this file
-- used to assert and the reason the deck is worth having: a room is not
-- a bottle of gas, it is a bottle of gas bolted to a tonne of hull.
local air_only = (pipe_e0 + n_room_0 * molar_energy(T20C) - n_room_1 * offset)
    / (n_room_1 * cv)
-- The same injected energy is spread over three times the air per tile,
-- so the gas-alone rise is the 50 K floor divided by CELL_VOLUME_M3.
assert(
    air_only > T20C + 50.0 / atmos_cell.CELL_VOLUME_M3,
    "gas alone would have been scalding: " .. air_only
)
assert(blended < T20C + 5.0, "and the room is barely warm instead: " .. T20C .. " -> " .. blended)
assert(blended > T20C, "warmer, though -- the joules did arrive: " .. blended)
assert(
    blended < hot_k - 400.0,
    "and nothing like as hot as what arrived -- it is not the pipe's "
        .. "temperature: "
        .. hot_k
        .. " vs "
        .. blended
)

-- The last cross-check, between the two readouts a room actually has:
-- the gauge is the ideal gas law applied to the moles and the
-- temperature the analyzer just printed. A blend that warmed the air
-- without the pressure following would be a thermometer disagreeing
-- with the station it is standing in.
near(
    assert(t.room_pressure(px, py)),
    total(px, py) * R_GAS * blended / TILE_L,
    0.05,
    "and the gauge on the wall agrees with the thermometer in your hand"
)

-- ---------------------------------------------------------------
-- IN DEAD SPACE, A ROOM COOLS -- AND IT COOLS BY STEFAN-BOLTZMANN.
--
-- One tile, walled on all four sides, and nothing in it but air and the
-- steel it stands on. The sky is the real one this time: the microwave
-- background at 2.7 K and no star, which is what a mode that says
-- nothing about where the station is parked gets.
--
-- The claim is the CLOSED FORM. A body of heat capacity C radiating
-- over an area A into a sink cold enough to ignore cools as
-- dT/dt = -sigma*A*T^4/C, which integrates to
-- 1/T1^3 - 1/T0^3 = 3*sigma*A*t/C, so where it is after ten minutes is
-- arithmetic and not a guess. Both halves of that are readable: C is
-- `assert(t.deck(x, y)).capacity`, and A is emissivity times area -- 0.5 for
-- painted steel (content/tuning.luau) over two slab faces per solid,
-- because a deck has a face over it and a face under it, plus the same
-- again for each of the four walls, every one of which leans on this
-- tile alone and hands it the lot.
--
-- Why the answer is only good to 0.05 K: the air over the deck is a
-- second body, and it hands its own joules down as the deck cools. It
-- is a three-hundredth of the deck's capacity here, so it can slow the
-- fall by about a hundredth of a kelvin and no more. Anything larger
-- than that is the engine, not the air.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "one cold tile",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "###",
                "#.#",
                "###",
            ],
            structures: [(1, 1, "player_spawn")],
        ),
    ],
    roof: [
        "...",
        "...",
        "...",
    ],
)]==],
    7,
    "free_build"
)

t.set_environment({ sink_k = 2.7, insolation = 0 })
t.tick()

local cell_c = assert(t.deck(1, 1)).capacity
near(
    cell_c,
    20000.0 + 4.0 * 62500.0,
    1e-6,
    "the deck is its own 20 000 J/K plus four walls that lean on nothing else"
)
near(assert(t.deck(1, 1)).temperature, T20C, 1e-9, "and it opens at room temperature")
local cell_radiated_0 = t.space_radiated()

-- 0.5 emissivity, two slab faces, one square meter a tile: the deck's
-- own share, plus one whole wall's share for each of the four.
local EPS = 0.5
local cell_a = EPS * 2.0 + 4.0 * (EPS * 2.0)
near(cell_a, 5.0, 1e-12, "five square meters of gray body faces the sky")

t.run_seconds(600)

local closed = math.pow(1.0 / math.pow(T20C, 3) + 3.0 * SIGMA * cell_a * 600.0 / cell_c, -1.0 / 3.0)
assert(T20C - closed >= 4.0, "ten minutes in dead space is worth real kelvin: " .. closed)
-- A deck's hull account settles on its FLOOR VISIT, every 16 atmos ticks
-- (8 s), so a reading taken between two visits lags by up to a stride of
-- radiation -- about 0.06 K on this deck (docs/matter-world/thermal.md).
near(
    assert(t.deck(1, 1)).temperature,
    closed,
    0.15,
    "AND THE DECK IS WHERE THE FOURTH-POWER LAW PUTS IT"
)
assert(
    t.space_radiated() - cell_radiated_0 >= 1.0,
    "with the joules booked as having left the world: " .. t.space_radiated()
)

-- ---------------------------------------------------------------
-- ...AND THE MIDDLE OF A ROOM COOLS FASTER THAN ITS CORNERS.
--
-- The same law, read as geometry. A wall is one object with one heat
-- capacity and two faces, shared among the open tiles that lean on it
-- (docs/MATTER-WORLD.md §5), so a corner tile is bolted to two walls' worth
-- of steel while a tile in the middle of the floor stands on its own
-- deck alone. Both radiate; the corner carries seven times the capacity
-- and only three times the area, so it falls at less than half the rate.
--
-- This is why a cooling room is not one number, and why every other
-- block in this file parks the station under an inert sky before
-- weighing anything: a room bleeding into space grows a temperature map
-- across its own floor, and gas drifts towards the cold end of it.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "cold room",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#.a..#",
                "#....#",
                "#...g#",
                "######",
            ],
            structures: [(2, 2, "player_spawn"), (2, 2, "apn")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    7,
    "free_build"
)

t.set_environment({ sink_k = 2.7, insolation = 0 })
t.tick()

near(assert(t.deck(1, 1)).capacity, 20000.0 + 2.0 * 62500.0, 1e-6, "a corner leans on two walls")
near(assert(t.deck(2, 2)).capacity, 20000.0, 1e-6, "and the middle of the floor on none")

t.run_seconds(600)
local corner_k = assert(t.deck(1, 1)).temperature
local middle_k = assert(t.deck(2, 2)).temperature
assert(T20C - corner_k >= 1.0, "the corner cooled: " .. corner_k)
assert(
    corner_k - middle_k >= 2.0,
    "and the middle of the room cooled further, standing on less steel: "
        .. middle_k
        .. " vs "
        .. corner_k
)

-- ---------------------------------------------------------------
-- UNDER A STAR, THE SAME DECK WARMS.
--
-- Insolation is the other half of step 5d and it uses the same eA: a
-- gray body absorbs exactly the fraction it emits (Kirchhoff), and the
-- sun reaches one face of a slab that radiates from two, which is the
-- halving in `P_in = S*eA/2`. At 2700 W/m^2 -- a close solar orbit, the
-- rarest roll on the station's roster -- that beats what a
-- room-temperature hull radiates several times over, so the deck climbs
-- instead of falling, and the net register runs NEGATIVE: sunlight is
-- energy arriving from outside the world's own books.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "one hot tile",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "###",
                "#.#",
                "###",
            ],
            structures: [(1, 1, "player_spawn")],
        ),
    ],
    roof: [
        "...",
        "...",
        "...",
    ],
)]==],
    7,
    "free_build"
)

t.set_environment({ sink_k = 2.7, insolation = 2700 })
t.tick()
near(assert(t.deck(1, 1)).temperature, T20C, 1e-9, "the same deck, opening at the same place")

t.run_seconds(600)
local warmed = assert(t.deck(1, 1)).temperature
assert(warmed - T20C >= 5.0, "ten minutes sunward warms the deck: " .. warmed)
assert(
    t.space_radiated() <= 0.0,
    "and the net radiated register runs backwards under a star: " .. t.space_radiated()
)

-- The station knows where it is parked, and the spec reads it back.
local sky = t.environment()
assert(sky.sink_k == 2.7, "the sink is the one that was set: " .. sky.sink_k)
assert(sky.insolation == 2700, "and so is the sunlight: " .. sky.insolation)
assert(sky.id == "custom", "a hand-set sky stops being the roster's roll and says so: " .. sky.id)
