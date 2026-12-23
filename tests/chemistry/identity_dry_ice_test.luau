local ui_controls = require("@helpers/ui_controls")
local atmos_cell = require("@helpers/atmos_cell")

-- IDENTITY: one carbon dioxide, in all three phases, out of one
-- canister.
--
-- CO2 is the substance the old split could not hold. tg has a
-- `/datum/gas/carbon_dioxide` in the air and a
-- `/datum/reagent/carbondioxide` in a beaker and nothing at all in
-- between, because tg's phase model is a boiling point and CO2 has no
-- boiling point: its solid's vapor pressure clears one atmosphere at
-- 194.7 K, thirty kelvin BELOW the 216.55 K triple point, so a block of
-- it on a warm deck goes straight to gas and never puddles. A `boil`
-- spelling is refused for that reason (substances/co2.luau) and the
-- file authors the triple point instead.
--
-- What that buys is this spec. One canister of the gas the station's
-- air is made of, and out of it: a bottle of LIQUID carbon dioxide
-- under five and a half megapascals, a bottle of DRY ICE at thirty
-- kilopascals, and two spills that behave completely differently on
-- the same 293 K deck. Same id, same registry row, same `co2` a
-- scrubber filters and a crewman's waste column counts.
--
-- Every number below is the substance file's own diagram evaluated in
-- Luau and compared against what the gauge reads, so nothing here is a
-- magic constant: if the file's latent heats change, this spec moves
-- with them.

-- The two Clausius-Clapeyron lines the registry builds out of
-- substances/co2.luau: triple point 216.55 K at 517 kPa, l_fus 9020,
-- l_vap 16200 J/mol. The sublimation line is Hess's law -- L_sub =
-- L_fus + L_vap -- and is never authored (docs/MATTER.md).
-- P(T) = p_a * exp(k * (1/T - 1/T_a)), k = -L/R.
-- NOBODY IN HERE IS BREATHING. A crewman with lungs is a chemical
-- plant standing in the room: his lungs are a driven vessel that holds
-- several liters of the air inside itself and turns what it takes in
-- into something else (docs/BIOLOGY.md, `matter/vessel/bellows.rs`). That
-- is a source and a sink, and the books below are the ATMOSPHERICS
-- engine's -- so the crew are switched off as scaffolding, the same
-- standing `t.set_health` has.
t.set_round_flag("lunatic/tfs:breathing", false)

local R = 8.314462618
local TRIPLE_K, TRIPLE_PA = 216.55, 517000.0
local CRITICAL_K = 304.1

local function line_kpa(latent: number, temp_k: number)
    return TRIPLE_PA * math.exp((-latent / R) * (1.0 / temp_k - 1.0 / TRIPLE_K)) / 1000.0
end

local function vapor_kpa(temp_k: number)
    return line_kpa(16200.0, temp_k)
end

local function sublimation_kpa(temp_k: number)
    return line_kpa(9020.0 + 16200.0, temp_k)
end

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

t.world(
    [==[(
    name: "the cold bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#o.a..#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            items: [(2, 3, "bottle")],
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

-- An INERT SKY. The roster's default parks this station under a star
-- pouring 2.7 kW/m2 into the hull, which warms a sealed room by seven
-- kelvin every five minutes -- and every claim below is about a tile
-- that got COLDER. A sky at the station's own temperature radiates
-- exactly what it absorbs, which is what makes "colder than the tile
-- next to it" a statement about the dry ice rather than about the
-- clock (queries.rs, `set_environment`).
t.set_environment({ sink_k = 293.15, insolation = 0.0 })

local p = t.join()
t.tick()

local heater = assert(t.target_at(p, 3, 2), "the target is visible")
local can = assert(t.target_at(p, 2, 1), "the target is visible")
local jar = assert(t.target_at(p, 2, 3, "bottle"), "the target is visible")

local function phases(handle: SpecObservedTarget)
    local reading = t.vessel(handle)
    assert(reading ~= nil, "that is a vessel")
    return reading.contents.co2 or { solid = 0, liquid = 0, gas = 0 }
end

local function solid(handle: SpecObservedTarget)
    return phases(handle).solid or 0.0
end

local function liquid(handle: SpecObservedTarget)
    return phases(handle).liquid or 0.0
end

local function gas(handle: SpecObservedTarget)
    return phases(handle).gas or 0.0
end

local function tile_co2(x: number, y: number)
    local gases = t.room_gas(x, y)
    return (gases and gases.co2) or 0.0
end

-- Every mole of carbon in the room's air, plus whatever the settling
-- sweep booked off a tile that went quiet holding a trace of it
-- (lunatic docs/MATTER-WORLD.md §3 step 8). Sublimated gas does not
-- stay over the ice that made it -- it crosses a link as soon as the
-- raw imbalance is worth chasing -- so what a spill weighs is the
-- ROOM's carbon and never one tile's.
local function room_co2()
    local n = t.nullified().co2 or 0.0
    for x = 1, 5 do
        for y = 1, 3 do
            n = n + tile_co2(x, y)
        end
    end
    return n
end

-- Dock the bottle, dial the chamber, and let it get there. The
-- thermostat works both ways -- it closes a fixed share of the gap to
-- the setpoint every pass, from whichever side it is on
-- (matter/vessel/heat.rs) -- so the reaction chamber is the station's
-- refrigerator as well as its hotplate, and no second machine has to
-- exist for this spec to be reachable.
local function condition(target_k: number, secs: number)
    t.click(p, 3, 2, heater)
    t.tick()
    t.click(p, 3, 2, heater)
    t.tick()
    ui_controls.set(p, "temperature", target_k)
    t.run_ticks(2)
    if ui_controls.record(ui_controls.state(p).data).on ~= true then
        ui_controls.toggle(p, "on")
    end
    t.run_ticks(2)
    t.run_seconds(secs)
end

local function undock()
    if ui_controls.record(ui_controls.state(p).data).on == true then
        ui_controls.toggle(p, "on")
        t.run_ticks(2)
    end
    ui_controls.toggle(p, "eject")
    t.run_ticks(2)
    assert(t.hands(p).held == "bottle", "the bottle comes back out")
end

-- ---------------------------------------------------------------
-- ONE: NINETY ATMOSPHERES, AND THE CRITICAL ISOTHERM.
--
-- A canister charged past CO2's own vapor pressure condenses, and
-- condensing at fixed energy pays the latent heat straight back into
-- the vessel -- so it warms itself until it reaches the one
-- temperature above which no pressure whatsoever will condense it, and
-- stops there. That temperature is authored (304.1 K, `critical` in
-- substances/co2.luau) and never derived (D8). A canister sitting
-- exactly on its own critical isotherm with a liquid row under a gas
-- row is not a coincidence: it is the only place the arithmetic can
-- come to rest.
-- ---------------------------------------------------------------
assert(t.charge({ x = 2, y = 1 }, "co2", 9000.0), "ninety atmospheres of carbon dioxide")
t.run_seconds(5)
local bottle_line = assert(t.vessel(can), "the vessel has a reading")
near(
    bottle_line.temp_k,
    CRITICAL_K,
    0.01,
    "the canister settled on the critical isotherm: " .. bottle_line.temp_k .. " K"
)
assert(liquid(can) > 100.0, "with liquid carbon dioxide in it: " .. liquid(can) .. " mol")

local booked = t.matter_totals()
local charged_co2 = booked.substances.co2
assert(charged_co2 > 7000.0, "and the books know about all of it: " .. charged_co2 .. " mol")

-- ---------------------------------------------------------------
-- TWO: A BOTTLE OF LIQUID CARBON DIOXIDE.
--
-- The bottle comes off the valve at the line's own temperature, which
-- is the critical isotherm, so what it is carrying is a gas -- there
-- is no condensation above 304.1 K however hard the valve pressed.
-- Put it in the chamber at station temperature and the same moles
-- become a liquid under their own vapor pressure, which is 5.4 MPa
-- and is why nobody carries this in a beaker.
-- ---------------------------------------------------------------
t.click(p, 2, 3, jar)
t.run_ticks(2)
assert(t.hands(p).held == "bottle", "the bottle is in hand")
t.click(p, 2, 1, can)
t.run_ticks(4)
local drawn = assert(t.vessel(jar)).moles
assert(drawn > 0.15, "it came away with carbon dioxide: " .. drawn .. " mol")
near(liquid(jar), 0.0, 1e-12, "and none of it is liquid, because it is over the critical point")
near(gas(jar), drawn, 1e-12, "all of it is gas")

condition(293.15, 300)
assert(liquid(jar) > 0.05, "at station temperature it is a LIQUID: " .. liquid(jar) .. " mol")
near(
    assert(t.holder_kpa(jar)),
    vapor_kpa(assert(t.holder_k(jar))),
    0.01 * vapor_kpa(assert(t.holder_k(jar))),
    "standing at its own vapor pressure"
)
near(solid(jar), 0.0, 1e-12, "and no solid, because 293 K is well over the triple point")
undock()

-- ---------------------------------------------------------------
-- THREE: TIP IT OUT, AND IT FLASHES.
--
-- A tip takes the CONDENSED phases and leaves the vapor behind
-- (items/bottle.luau), so what lands on the deck is liquid carbon
-- dioxide at one atmosphere -- a hundred and ten kelvin over the
-- temperature its own vapor line puts it at, and a hundred and
-- fifteen kilopascals under the pressure it needs to stay a liquid at
-- all. It does not puddle. It is gas before anybody looks down, and
-- the tile it landed on paid the latent heat.
-- ---------------------------------------------------------------
local floor_k = assert(t.room_temperature(1, 2))
local gauge = assert(t.holder_kpa(jar))
local flashed = liquid(jar)
t.click_tile(p, 1, 2)
t.run_ticks(4)
near(liquid(jar), 0.0, 1e-12, "the liquid all went")
near(tile_co2(1, 2), flashed, 1e-9, "and it is standing on the tile as GAS: " .. tile_co2(1, 2))
-- The latent heat is a fixed dose into the tile's air, which holds
-- CELL_VOLUME_M3 times the 1 m3 cell's heat, so the drop is a third: 0.5 K / 3.
assert(
    assert(t.room_temperature(1, 2)) < floor_k - 0.5 / atmos_cell.CELL_VOLUME_M3,
    "which cost the deck it landed on: " .. floor_k .. " -> " .. assert(t.room_temperature(1, 2))
)
-- The bottle's gauge falls, and the reason is geometry rather than
-- cold: the same vapor now has the whole shell to be spread through
-- instead of the sliver over the liquid. Its TEMPERATURE does not
-- move at all -- a parcel leaves carrying its own energy, always
-- (`Mixture::draw`, lunatic-matter/src/mixture.rs) -- which is why the
-- kelvin that went missing turned up in the room and not in the glass.
assert(
    assert(t.holder_kpa(jar)) < gauge,
    "the bottle's gauge fell: " .. gauge .. " -> " .. assert(t.holder_kpa(jar))
)

-- ---------------------------------------------------------------
-- FOUR: THE SAME BOTTLE, THIRTY KELVIN UNDER THE TRIPLE POINT.
--
-- Below 216.55 K the liquid does not exist -- the melting line is
-- vertical and pressure-independent (D7), and the only two phases left
-- are solid and its own vapor. So the chamber at 180 K makes DRY ICE,
-- and the gauge falls from fifty-four atmospheres to a third of one,
-- because what a solid holds over itself is the SUBLIMATION line and
-- that line is much lower. Thirty kilopascals is the whole of the
-- pressure in a bottle of dry ice, and it is a number this file
-- computes out of two latent heats it never authored together.
-- ---------------------------------------------------------------
t.click(p, 2, 1, can)
t.run_ticks(4)
local recharged = assert(t.vessel(jar)).moles
assert(recharged > 0.15, "recharged off the same line: " .. recharged .. " mol")

condition(180.0, 300)
assert(solid(jar) > 0.15, "the bottle is holding DRY ICE: " .. solid(jar) .. " mol")
near(liquid(jar), 0.0, 1e-12, "and not one mole of liquid, under the triple point")
near(
    assert(t.holder_kpa(jar)),
    sublimation_kpa(assert(t.holder_k(jar))),
    0.02 * sublimation_kpa(180.0),
    "its gauge reads the sublimation line: " .. assert(t.holder_kpa(jar)) .. " kPa"
)
assert(
    assert(t.holder_kpa(jar)) < 50.0,
    "which is under half an atmosphere: " .. assert(t.holder_kpa(jar))
)
undock()

-- ---------------------------------------------------------------
-- FIVE: DRY ICE ON A WARM DECK.
--
-- The other half of the same spill. A solid arrives, LINGERS -- long
-- enough that a tile reads it as matter that is not gas yet -- and
-- then loses its whole mass to `co2:gas` over the next half minute,
-- taking 25.2 kJ per mole out of the tile to do it. The control tile
-- two squares away is the assertion's other half: the room is under an
-- inert sky and nothing else in it is moving, so the gap between the
-- two tiles is the ice.
-- ---------------------------------------------------------------
local ice = solid(jar)
local deck_k = assert(t.room_temperature(1, 3))
local carbon_0 = room_co2()
local function room_mean_k(): number
    local sum = 0.0
    for x = 1, 5 do
        for y = 1, 3 do
            sum += assert(t.room_temperature(x, y)) / 15
        end
    end
    return sum
end
-- Not 293.15 K: the chamber made its cold by pumping the heat into this room.
local before_k = room_mean_k()
assert(before_k > 293.15, "cooling the bottle warmed the room: " .. before_k)
t.click_tile(p, 1, 3)
t.run_ticks(4)
-- Four ticks in, what is on the deck is still ICE. Sublimation has
-- begun -- the tile's own vapor is carried off as soon as the raw
-- imbalance across a link is worth chasing (lunatic
-- docs/MATTER-WORLD.md §3 step 4), so the jar starts losing mass at
-- once instead of stalling under its own gas -- but a few per cent of
-- it has gone, not the whole, which is the claim: a jar of dry ice put
-- down is a solid on the floor and not a puff.
assert(
    tile_co2(1, 3) < ice * 0.15,
    "the moment it lands it is still ICE on the deck: "
        .. tile_co2(1, 3)
        .. " gas of "
        .. ice
        .. " mol"
)
-- The same sublimation heat into the tile's 3 m3 air: 0.5 K / CELL_VOLUME_M3.
assert(
    assert(t.room_temperature(1, 3)) < deck_k - 0.5 / atmos_cell.CELL_VOLUME_M3,
    "and it is already cooling the tile: " .. deck_k .. " -> " .. assert(t.room_temperature(1, 3))
)

-- THE GAP is read while the ice is still sublimating. The control tile
-- two squares away is the other end of it: the sky is inert and nothing
-- else in the room is running, so a tile a degree colder than its
-- neighbor is the ice and nothing more. It is read early because the
-- room does not keep the gap: once the patch of air has gone quiet it
-- averages to one temperature (lunatic docs/matter-world/groups.md,
-- "breakdown", five quiet cycles), which is tg's own behavior and
-- happens a few seconds in.
t.run_seconds(3)
local gap_far = assert(t.room_temperature(4, 3))
assert(
    assert(t.room_temperature(1, 3)) < gap_far - 0.25,
    "three seconds in, the tile the ice is on is the cold one: "
        .. assert(t.room_temperature(1, 3))
        .. " vs "
        .. gap_far
)

t.run_seconds(27)
-- Weighed over the room. The ice's whole mass is gas half a minute
-- later, and by then it has spread off the tile it sublimated on --
-- which is why the tile itself is no longer the place to read it.
near(
    room_co2() - carbon_0,
    ice,
    1e-3,
    "half a minute later it is all gas: " .. (room_co2() - carbon_0) .. " mol"
)
-- And the cold it took has gone into the room: its mean sits under what it
-- was before the spill. The sky is inert and the crew are switched
-- off, so that drop is the ice's alone -- on 1 m3 cells more than a
-- quarter of a kelvin (the sublimation took its 25.2 kJ per mole out of
-- the air) and less than half of one (one jar's share of a whole room's
-- heat capacity), and a CELL_VOLUME_M3-th of each here, the same joules
-- in that many times the air.
--
-- The MEAN, because the room is not flat on tall cells. The patch that
-- averages is the one the jar's gas front excites, and a cell joins it
-- only by moving MINIMUM_AIR_RATIO_TO_MOVE of its own standard (tg
-- atmos_core.dm:100), so on 3 m3 cells the front reaches seven of the
-- fifteen tiles and the step it leaves, 0.28 K, is under the 0.5 K a
-- temperature share needs before it runs (atmos_core.dm:110).
local room_k = room_mean_k()
assert(
    room_k < before_k - 0.25 / atmos_cell.CELL_VOLUME_M3,
    "the room as a whole is colder for the ice: " .. before_k .. " -> " .. room_k
)
near(room_k, before_k, 0.5 / atmos_cell.CELL_VOLUME_M3, "and only by what one jar of ice can take")

-- ---------------------------------------------------------------
-- SIX: THE BOOKS.
--
-- Every mole of carbon dioxide in this spec came out of one canister
-- and went where a transfer put it. Nothing was pressed, nothing was
-- reacted, nothing was metabolized, and the two spills were transfers
-- like any other -- so the station's carbon dioxide is the SAME NUMBER
-- it was before the bottle was ever picked up, across three phases,
-- two vessels, two tiles and a canister.
-- ---------------------------------------------------------------
local closed = t.matter_totals()
near(
    closed.substances.co2,
    charged_co2,
    1e-9,
    "not one mole of it was made or lost: " .. closed.substances.co2 .. " vs " .. charged_co2
)
near(closed.moles, booked.moles, 1e-9, "nor of anything else in the room")
