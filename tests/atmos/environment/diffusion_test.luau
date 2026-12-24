local clock = require("@helpers/clock")
local composition = require("@helpers/composition")
local atmos_cell = require("@helpers/atmos_cell")
local power = require("@helpers/power")

-- Free gas, moving by itself. No pipe anywhere on any map below, no
-- machine, no vent, nobody switching anything on: just rooms, the walls
-- between them, and what the air does about it.
--
-- Everything else in the atmospherics suite is about the KIT. This is
-- the substrate under all of it: a room is one cell per TILE
-- (docs/MATTER.md §7), gas crosses between two of them only where there
-- is a link to cross (tg's `atmos_adjacent_turfs`,
-- `LINDA_system.dm:96-99`), and a wall is not a rule about gas -- it is
-- the absence of a cell to be linked to. A closed door and a glazed
-- pane seal their cell's links, and from down here there is no
-- difference between the three.
--
-- THE BOOKS ARE IN MOLES. A pressure that settled where you expected
-- proves nothing on its own -- an engine quietly making or destroying
-- gas would read perfectly on a gauge -- so every claim below is
-- weighed on `t.room_gas`, tile by tile and summed over the map.
-- Carbon dioxide is the tracer because nothing here can make or unmake
-- it: the one reaction in the roster is plasma fire, gated at 373.15 K
-- with no plasma in sight.
--
-- `t.foul_room` is precondition scaffolding standing in for lungs, the
-- same standing `t.set_health` has, and it is never an assertion.

-- NOBODY IN HERE IS BREATHING. A crewman with lungs is a chemical
-- plant standing in the room: his lungs are a driven vessel that holds
-- several liters of the air inside itself and turns what it takes in
-- into something else (docs/BIOLOGY.md, `matter/vessel/bellows.rs`). That
-- is a source and a sink, and the books below are the ATMOSPHERICS
-- engine's -- so the crew are switched off as scaffolding, the same
-- standing `t.set_health` has.
t.set_round_flag("lunatic/tfs:breathing", false)

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

-- How even "even" is, in moles on one tile: the crewman is warm, and air
-- thins by about a part in a thousand around a body. Sums stay exact.
local EVEN = 0.02

-- Moles of one gas over a tile, and every gas over a tile. A walled
-- tile has no cell at all, so `t.room_gas` answers nil there and both
-- read zero -- which is the honest arithmetic, not a guard.
local function held(x: number, y: number, which: string?): number
    local gas = t.room_gas(x, y)
    return gas and gas[assert(which)] or 0.0
end

local function total(x, y)
    local sum = 0.0
    for _, moles in pairs(t.room_gas(x, y) or {}) do
        sum = sum + moles
    end
    return sum
end

local function sum_over(
    tiles: { { number } },
    f: (number, number, string?) -> number,
    which: string?
): number
    local s = 0.0
    for _, tile in ipairs(tiles) do
        s = s + f(tile[1], tile[2], which)
    end
    return s
end

-- ---------------------------------------------------------------
-- A DOORWAY IS A DOORWAY.
--
-- Two rooms of different sizes with one tile of floor joining them --
-- six tiles west, nine east, and the gap between makes sixteen. Foul
-- ONE tile of the west room with sixteen moles of carbon dioxide and
-- leave the station alone.
--
-- What has to come out is not "the east room went up a bit". It is one
-- mole of CO2 on every tile of both rooms, because sixteen moles
-- through sixteen cells is one mole each and the gap has no opinion
-- about which side of it a cell is on. The COMPOSITION equalizes, not
-- merely the pressure -- a far room that came up to the same kPa on
-- nitrogen alone would pass a gauge test and kill somebody.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "doorway",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#..#...#",
                "#.....g#",
                "#..#..a#",
                "########",
            ],
            structures: [(6, 3, "player_spawn"), (6, 3, "apn")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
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
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
        "........",
    ],
)]==],
    7
)

-- An INERT SKY, and every map in this file gets one. A hull radiating
-- against a sink at its own temperature emits exactly what it absorbs,
-- so nothing here cools -- by physics, not by a bypass flag. It matters
-- because the tiles of a room do not cool at the SAME rate: a corner is
-- bolted to two walls' worth of steel and a middle tile stands on its
-- own deck alone, so a cooling room grows a temperature map, and gas
-- drifts towards the cold. That is real (room_temperature_test.luau
-- weighs it), and it is not what this file is about: what is asserted
-- below is where gas goes when nothing is pushing it anywhere.
t.set_environment({ sink_k = 293.15, insolation = 0 })

t.join()
t.tick()

local WEST = { { 1, 1 }, { 2, 1 }, { 1, 2 }, { 2, 2 }, { 1, 3 }, { 2, 3 } }
local GAP = { { 3, 2 } }
local EAST = {
    { 4, 1 },
    { 5, 1 },
    { 6, 1 },
    { 4, 2 },
    { 5, 2 },
    { 6, 2 },
    { 4, 3 },
    { 5, 3 },
    { 6, 3 },
}
local EVERY: { { number } } = {}
for _, room in ipairs({ WEST, GAP, EAST }) do
    for _, tile in ipairs(room) do
        EVERY[#EVERY + 1] = tile
    end
end
assert(#EVERY == 16, "sixteen tiles of station, and " .. #EVERY .. " counted")
assert(composition.matches(3, 1, { "station_base", "wall" }) and composition.matches(3, 3, { "station_base", "wall" }), "the dividing wall is a wall")
assert(composition.matches(3, 2, { "station_base", "floor_tiles" }), "with one tile of floor through it")

local air_0 = sum_over(EVERY, total)
near(assert(t.room_pressure(2, 2)), 101.325, 0.01, "the west room opens at one atmosphere")
near(assert(t.room_pressure(6, 3)), 101.325, 0.01, "and so does the east one")

-- Sixteen moles a meter-cube, painted as cell_moles(16.0): the same kPa on a 3 m3 cell.
t.foul_room(2, 2, "co2", atmos_cell.cell_moles(16.0))
t.tick()
near(held(2, 2, "co2"), atmos_cell.cell_moles(16.0), 1e-9, "all of it is standing on one tile")
assert(sum_over(EAST, held, "co2") == 0.0, "and none of it is next door yet")
near(assert(t.room_pressure(6, 3)), 101.325, 0.01, "which the far room's gauge agrees about")

-- A minute and a half, which is what it takes. Nobody does anything.
--
-- The PRESSURE is even within ten seconds: bulk flow relaxes the
-- fouled tile's surplus into the rooms, pushing air before it (lunatic
-- docs/matter-world/bulk-flow.md). The carbon dioxide itself then
-- spreads only by step 4's share toward equal partial pressure, which is
-- diffusion and slow: at a minute the fouled tile still holds about 1.35
-- moles per m3 (4.05 moles on its 3 m3 cell) and the far corner about 0.74
-- per m3. Once those moves fall under the
-- quantum the rooms go quiet and their group breaks down flat (lunatic
-- docs/matter-world/groups.md), exact by about 66 s and exact after.
t.run_seconds(90)

-- Sixteen cell_moles(16) spread over sixteen 3 m3 cells: cell_moles(1.0) each.
for _, tile in ipairs(EVERY) do
    near(
        held(tile[1], tile[2], "co2"),
        atmos_cell.cell_moles(1.0),
        EVEN,
        "one mole's worth on every tile, including " .. tile[1] .. "," .. tile[2]
    )
end
near(sum_over(WEST, held, "co2"), atmos_cell.cell_moles(6.0), EVEN, "six moles' worth in the west room")
near(sum_over(EAST, held, "co2"), atmos_cell.cell_moles(9.0), EVEN, "nine in the east one")
near(sum_over(GAP, held, "co2"), atmos_cell.cell_moles(1.0), EVEN, "and one standing in the doorway")
near(sum_over(EVERY, held, "co2"), atmos_cell.cell_moles(16.0), 1e-6, "the sixteen that went in, no more")
near(sum_over(EVERY, total), air_0 + atmos_cell.cell_moles(16.0), 1e-6, "and the map's whole book with it")

-- And the gauges agree, last rather than first: the pressure is a
-- CONSEQUENCE of the moles being where they are.
local west_kpa = t.room_pressure(1, 1)
local east_kpa = t.room_pressure(6, 3)
near(assert(west_kpa), assert(east_kpa), 0.05, "both rooms settle at one pressure")
assert(assert(west_kpa) > 101.5, "which is above where they started: " .. west_kpa)

-- ---------------------------------------------------------------
-- A WALL IS NOT A SLOW DOORWAY.
--
-- The same experiment with the gap bricked up. The west room is fouled
-- and the east room's book is asserted EXACTLY -- not "near", not
-- "within a mole", but the same floating-point numbers it opened the
-- shift with, two minutes later.
--
-- Exactness is the point. A barrier leaking one part in a million would
-- pass every tolerance in this file and would still be a station whose
-- vault slowly fills with whatever the corridor is breathing. There is
-- no cell on the far side of a wall to be linked to, so there is no
-- arithmetic here to be nearly right.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "party wall",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#a.#a.#",
                "#.g#.g#",
                "#######",
            ],
            structures: [(1, 1, "player_spawn"), (1, 1, "apn"), (4, 1, "apn")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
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
    ],
)]==],
    7
)

t.set_environment({ sink_k = 293.15, insolation = 0 }) -- inert sky, as above

t.join()
t.tick()

local SEALED = { { 4, 1 }, { 5, 1 }, { 4, 2 }, { 5, 2 } }
local FOULED = { { 1, 1 }, { 2, 1 }, { 1, 2 }, { 2, 2 } }

-- The neighbor's book, tile by tile, before anybody does anything.
local opening = {}
for n, tile in ipairs(SEALED) do
    opening[n] = {
        o2 = held(tile[1], tile[2], "o2"),
        n2 = held(tile[1], tile[2], "n2"),
        kpa = t.room_pressure(tile[1], tile[2]),
    }
    assert(opening[n].o2 > 0.0 and opening[n].n2 > 0.0, "the sealed room opens breathable")
end

-- Twelve moles per m3 painted on one 3 m3 cell (cell_moles(12.0)); the four
-- FOULED tiles then share it, so each holds cell_moles(3.0), the same kPa
-- the 1 m3 cells held.
t.foul_room(1, 1, "co2", atmos_cell.cell_moles(12.0))
t.run_seconds(120)

-- The fouled side did everything a fouled side does.
near(sum_over(FOULED, held, "co2"), atmos_cell.cell_moles(12.0), 1e-6, "the fouled room kept all of it")
for _, tile in ipairs(FOULED) do
    near(held(tile[1], tile[2], "co2"), atmos_cell.cell_moles(3.0), EVEN, "spread evenly across its own four tiles")
end
assert(
    assert(t.room_pressure(1, 1)) > 106.0,
    "and it is over-pressured for it: " .. tostring(t.room_pressure(1, 1))
)

-- The sealed side did nothing whatsoever.
for n, tile in ipairs(SEALED) do
    local x, y = tile[1], tile[2]
    assert(held(x, y, "co2") == 0.0, "NOT ONE MOLE crossed the wall onto " .. x .. "," .. y)
    assert(
        held(x, y, "o2") == opening[n].o2,
        "and its oxygen is the same number, exactly: "
            .. held(x, y, "o2")
            .. " vs "
            .. opening[n].o2
    )
    assert(held(x, y, "n2") == opening[n].n2, "and its nitrogen")
    assert(t.room_pressure(x, y) == opening[n].kpa, "and its gauge never twitched")
end

-- ---------------------------------------------------------------
-- A CLOSED DOOR IS A WALL THAT CHANGES ITS MIND.
--
-- Same argument on the barrier that is not permanent. A closed airlock
-- seals its cell's links, the identical treatment a glazed pane gets
-- and nothing else to it (`Atmos::set_barrier_sealed`) -- so while it
-- is shut it must be as absolute as the wall above, and the tile UNDER
-- the leaf is its own sealed pocket that hears nothing either. Then a
-- crewman opens it, and what could not cross a moment ago crosses. The
-- breaker goes once the leaf is open, so what is watched is gas through
-- a doorway rather than autoclose timing (airlock_test.luau owns that).
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "airlock between",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'D': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Door)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.aD.g#",
                "#######",
            ],
            structures: [(2, 1, "player_spawn"), (2, 1, "apn")],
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
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)

t.set_environment({ sink_k = 293.15, insolation = 0 }) -- inert sky, as above

local p = t.join()
t.tick()

local NEAR = { { 1, 1 }, { 2, 1 } }
local LEAF = { { 3, 1 } }
local FAR = { { 4, 1 }, { 5, 1 } }
assert(not assert(t.door_at(3, 1)).open, "the airlock starts shut")

local far_kpa_0 = assert(t.room_pressure(4, 1))
t.foul_room(1, 1, "co2", atmos_cell.cell_moles(10.0))
t.run_seconds(60)

-- Shut, it is the wall: exact on the far side, and exact under the leaf.
near(sum_over(NEAR, held, "co2"), atmos_cell.cell_moles(10.0), 1e-6, "all of it stayed this side")
near(held(1, 1, "co2"), atmos_cell.cell_moles(5.0), EVEN, "spread over the two tiles that could reach")
assert(sum_over(LEAF, held, "co2") == 0.0, "the tile under the leaf is its own pocket")
assert(sum_over(FAR, held, "co2") == 0.0, "and the far room heard NOTHING")
assert(t.room_pressure(4, 1) == far_kpa_0, "its gauge did not move at all")

-- A hand on the door. The leaf takes tg's 0.6 s to swing, and then the
-- breaker goes so nothing tidies up after us -- a dead motor holds
-- whatever position it had.
t.click(p, 3, 1, assert(t.target_at(p, 3, 1)))
t.run_ticks(clock.deadline_ticks(0.6) + 3) -- tg's 0.6 s swing, plus observation
assert(assert(t.door_at(3, 1)).open, "the airlock opened")
power.cut({ { 5, 1 } }, { { 2, 1 } })
t.run_seconds(1)
assert(assert(t.door_at(3, 1)).open, "and an unpowered leaf stays where it was left")

t.run_seconds(35)

-- Five tiles, ten cell_moles(10): cell_moles(2.0) on each, wherever it is standing.
for _, room in ipairs({ NEAR, LEAF, FAR }) do
    for _, tile in ipairs(room) do
        near(
            held(tile[1], tile[2], "co2"),
            atmos_cell.cell_moles(2.0),
            EVEN,
            "two moles' worth on " .. tile[1] .. "," .. tile[2] .. " once the door is open"
        )
    end
end
local crossed = sum_over(NEAR, held, "co2") + sum_over(LEAF, held, "co2")
near(
    crossed + sum_over(FAR, held, "co2"),
    atmos_cell.cell_moles(10.0),
    1e-6,
    "still the ten that went in"
)
near(
    assert(t.room_pressure(1, 1)),
    assert(t.room_pressure(5, 1)),
    0.01,
    "both rooms at one pressure"
)
assert(
    assert(t.room_pressure(5, 1)) > far_kpa_0,
    "the far room, which a shut door left untouched for a minute, is up: "
        .. far_kpa_0
        .. " -> "
        .. tostring(t.room_pressure(5, 1))
)

-- ---------------------------------------------------------------
-- A GRILLE STOPS THE CREWMAN, NOT THE AIR.
--
-- The pack's crossings say it in two rows: `walk` passes nothing,
-- so a bolted grille is a wall to a body; `gas` passes `grille`,
-- so the same tile is an open link to the air. One tile, both
-- answers at once -- unlike the shut door above, whose `door`
-- kind the gas row does not pass.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "grille between",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles"), (component: "grille")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#..g..#",
                "#######",
            ],
            structures: [(1, 1, "player_spawn")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)

t.set_environment({ sink_k = 293.15, insolation = 0 }) -- inert sky, as above

local walker = t.join()
t.tick()
assert(
    composition.matches(3, 1, { "station_base", "floor_tiles", "grille" }),
    "an unglazed grille stands in the gap"
)

-- The body stops at the mesh: east once stands him beside it, and
-- east again leaves him there.
t.move(walker, "east")
t.run_ticks(6)
local walker_x, walker_y = t.pos(walker)
assert(walker_x == 2 and walker_y == 1, "the crewman stands at the grille")
t.move(walker, "east")
t.run_ticks(6)
walker_x, walker_y = t.pos(walker)
assert(walker_x == 2 and walker_y == 1, "and the grille does not let him through")

local GRILLE_ROW = { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 4, 1 }, { 5, 1 } }
t.foul_room(1, 1, "co2", atmos_cell.cell_moles(10.0))
t.run_seconds(90)

-- The air went where the body could not: five tiles at
-- cell_moles(2.0) each, the grille's own tile included.
for _, tile in ipairs(GRILLE_ROW) do
    near(
        held(tile[1], tile[2], "co2"),
        atmos_cell.cell_moles(2.0),
        EVEN,
        "two moles' worth on " .. tile[1] .. "," .. tile[2] .. " through the grille"
    )
end
near(
    sum_over(GRILLE_ROW, held, "co2"),
    atmos_cell.cell_moles(10.0),
    1e-6,
    "still the ten that went in"
)
