local dock = require("@helpers/dock")
local ui_controls = require("@helpers/ui_controls")

-- The reaction chamber, from the outside: put a beaker in it, dial a
-- temperature, and the thing in the beaker gets there and STOPS there.
--
-- Everything here is a click or a window act -- the two surfaces a
-- crewman actually has -- and every reading is `t.holder_k`, which is
-- the derived temperature and never a stored field (invariant I2). A
-- spec about heating equipment can only be written against that.
--
-- What is deliberately NOT asserted is the joule book. The heater is a
-- virtual heat bath: its energy comes off the mains, so the beaker
-- gains joules that came from nowhere in the matter world's terms
-- (matter/vessel/heat.rs states the doctrine, and the temperature
-- control unit's file states it at length). What IS assertable is the
-- shape of the approach and the arrest at the dial, from both sides.
local T20C = 293.15

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

local function dock_data(ui: unknown): ui_controls.Record
    return ui_controls.record(assert(ui_controls.record(ui).data, "missing script data"))
end

local function thermostat_target_k(ui: unknown): number
    local row = ui_controls.record(assert(dock_data(ui).target_k, "missing target_k dial"))
    return ui_controls.number(row.value)
end

local function docked_temp_k(ui: unknown): number
    local matter = ui_controls.record(assert(ui_controls.live_value(ui, "matter.dock"), "missing matter.dock"))
    return ui_controls.number(matter.temperature_k)
end

t.world(
    [==[(
    name: "chem bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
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
                "#o.a#g#",
                "#######",
            ],
            structures: [(1, 1, "player_spawn"), (3, 1, "apn")],
            items: [(1, 1, "beaker.libital"), (1, 1, "oxygen_tank")],
            machines: [(2, 1, "chem_heater")],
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
    0
)

local p = t.join()
t.tick()

local heater = t.target_at(p, 2, 1)
assert(heater ~= nil, "a chamber stands on the bench")

-- ---------------------------------------------------------------
-- AN EMPTY HAND ASKS; A FULL ONE LOADS.
-- ---------------------------------------------------------------
t.click(p, 2, 1, heater)
t.tick()
local ui = ui_controls.record(t.ui(p))
assert(ui, "an empty hand opens the panel")
assert(ui.document == "script", "which is a script dock document")
assert(ui_controls.live_value(ui, "dock.vessel") == nil, "and it says there is nothing in it")
near(
    thermostat_target_k(ui),
    300.0,
    1e-9,
    "the dial opens at tg's 300 K"
)
t.ui_close(p)

-- Only a vessel docks. A sealed tank is no vessel: the click passes it
-- by and the tank stays in hand.
local tank = assert(t.target_at(p, 1, 1, "oxygen_tank"))
t.click(p, 1, 1, tank)
t.tick()
assert(t.hands(p).held == "oxygen_tank", "the tank is in hand")
t.click(p, 2, 1, heater)
t.run_ticks(2)
assert(t.hands(p).held == "oxygen_tank", "the dock refuses a sealed tank")
t.ui_close(p)
t.drop(p)
t.tick()

local beaker = assert(t.target_at(p, 1, 1, "beaker.libital"))
t.click(p, 1, 1, beaker)
t.tick()
assert(t.hands(p).held == "beaker.libital", "the beaker is in hand")
near(assert(t.holder_k(beaker)), T20C, 0.01, "at room temperature, as everything ships")

t.click(p, 2, 1, heater)
t.tick()
assert(t.hands(p).held == nil, "clicking the chamber with it puts it IN")
assert(t.contents(beaker) ~= nil, "the same entity, with the same contents")
assert(#dock.rows("beaker") > 0, "the dock is on the record")

-- ---------------------------------------------------------------
-- SWITCHED OFF, IT IS FURNITURE.
-- ---------------------------------------------------------------
t.click(p, 2, 1, heater)
t.tick()
ui = ui_controls.record(t.ui(p))
assert(
    ui_controls.live_value(ui, "dock.vessel") == "beaker (libital)",
    "the panel names what is in it"
)
assert(dock_data(ui).on == false, "and it is switched off out of the crate")
t.run_seconds(20)
-- A third of a kelvin of slack, not a hundredth: the beaker is open,
-- and evaporation into its own headspace carries a little latent heat
-- away with it. The headspace is the real one now -- nineteen of the
-- glass's fifty milliliters (docs/MATTER.md 5) -- so there is more of
-- it to saturate and a little more heat goes with the vapor. It is
-- still under the deck coupling's half-kelvin deadband, which is why
-- nothing pulls it back.
near(assert(t.holder_k(beaker)), T20C, 0.3, "a chamber nobody switched on moves nothing")

-- ---------------------------------------------------------------
-- THE APPROACH, AND THE ARREST.
--
-- tg's arithmetic closes a fixed FRACTION of the remaining gap every
-- pass (chem_heater.dm:172), so what a spec can pin is that the
-- temperature only ever climbs, that it gets there, and that it stops
-- -- not a number per tick.
-- ---------------------------------------------------------------
ui_controls.set(p, "temperature", 350)
ui_controls.toggle(p, "on")
t.run_ticks(2)
assert(dock_data(ui_controls.state(p)).on == true, "the element is on")
near(
    thermostat_target_k(ui_controls.state(p)),
    350.0,
    1e-9,
    "and the dial is where it was put"
)

local last = assert(t.holder_k(beaker))
for _ = 1, 12 do
    t.run_seconds(1)
    local now = assert(t.holder_k(beaker))
    assert(assert(now) > last, "it climbs every pass: " .. assert(last) .. " -> " .. now)
    assert(assert(now) <= 350.0 + 1e-9, "and never crosses the dial: " .. now)
    last = now
end
-- A kelvin and a half of slack at the top, because the arrest is a
-- BALANCE and not a stop: the glass is open, and at 350 K it is losing
-- latent heat to the room as fast as the element can put sensible heat
-- in. It settles just under the dial and stays there.
t.run_seconds(120)
near(assert(t.holder_k(beaker)), 350.0, 1.5, "given long enough it arrives")
local held = assert(t.holder_k(beaker))
t.run_seconds(60)
near(assert(t.holder_k(beaker)), assert(held), 0.05, "and then it sits there")
-- ...and the element never gets to stop. The balance is a kelvin and
-- a bit under the dial, which is outside the panel's own deadband, so
-- the window keeps saying the machine is working -- which it is.
assert(
    docked_temp_k(t.ui(p)) < 350.0 - 1.0,
    "the panel says it is still climbing"
)

-- ---------------------------------------------------------------
-- ...AND THE SAME MACHINE COMING BACK DOWN.
--
-- tg's chem heater is a heater by name and a THERMOSTAT by arithmetic:
-- the same line with a negative gap cools. Dialing under the beaker
-- is the whole test.
-- ---------------------------------------------------------------
ui_controls.set(p, "temperature", 310)
t.run_ticks(2)
assert(docked_temp_k(t.ui(p)) > 310.0 + 1.0, "the vessel is over the dial now")
last = assert(t.holder_k(beaker))
for _ = 1, 12 do
    t.run_seconds(1)
    local now = assert(t.holder_k(beaker))
    assert(assert(now) < last, "it falls every pass: " .. assert(last) .. " -> " .. now)
    assert(assert(now) >= 310.0 - 1e-9, "and never crosses the dial from above: " .. now)
    last = now
end
t.run_seconds(150)
near(assert(t.holder_k(beaker)), 310.0, 0.5, "arriving from above, and arresting there")

-- ---------------------------------------------------------------
-- AND YOU GET IT BACK.
-- ---------------------------------------------------------------
local warm = assert(t.holder_k(beaker))
ui_controls.toggle(p, "eject")
t.run_ticks(2)
assert(t.hands(p).held == "beaker.libital", "the eject button hands it back")
near(assert(t.holder_k(beaker)), assert(warm), 0.5, "still carrying the heat it was given")
assert(#dock.undocked_rows("beaker") > 0, "and the eject is on the record too")
assert(
    ui_controls.live_value(t.ui(p), "dock.vessel") == nil,
    "the panel agrees there is nothing in it"
)

-- ...and a vessel IN A HAND is a vessel you are insulating: the deck
-- coupling is for things lying on the deck (matter/vessel/heat.rs), so
-- carrying a hot beaker around costs it nothing THE ROOM could take.
-- What it does still lose is its own latent heat: an open beaker is
-- evaporating into nineteen milliliters of its own headspace, faster
-- the warmer it is, and twenty seconds of that is half a kelvin. Six
-- tenths of slack keeps the claim -- no deck coupling in a hand --
-- while telling the truth about the vapor.
t.run_seconds(20)
near(
    assert(t.holder_k(beaker)),
    assert(warm),
    0.6,
    "carried, it keeps every joule the room could take"
)

-- Put it down and the room gets to work on it. tg has no ambient
-- coupling at all; this is the deliberate departure that makes a beaker
-- left standing about behave like a beaker left standing about.
t.drop(p)
t.run_seconds(20)
assert(
    assert(t.holder_k(beaker)) < assert(warm) - 1.0,
    "on the deck it cools towards the room: " .. assert(t.holder_k(beaker))
)
assert(assert(t.holder_k(beaker)) > T20C, "though not instantly: " .. assert(t.holder_k(beaker)))

-- ---------------------------------------------------------------
-- NO POWER, NO HEAT.
--
-- A switched-on chamber on a dead outlet drives nothing even when
-- dialed well above room temperature.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "dark chem heater",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(1, 1, "beaker.libital")],
            machines: [(2, 1, "chem_heater")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    0
)
local dark_p = t.join()
t.tick()
local dark_beaker = assert(t.target_at(dark_p, 1, 1, "beaker.libital"))
local dark_heater = assert(t.target_at(dark_p, 2, 1, "chem_heater"))
t.click(dark_p, 1, 1, dark_beaker)
t.tick()
t.click(dark_p, 2, 1, dark_heater)
t.tick()
t.click(dark_p, 2, 1, dark_heater)
t.tick()
assert(
    ui_controls.live_value(ui_controls.state(dark_p), "dock.powered") == false,
    "the panel reports the heater is unpowered"
)
ui_controls.toggle(dark_p, "on")
t.run_ticks(2)
assert(t.ui(dark_p) == nil, "toggling an unpowered corded heater closes its panel")
t.run_seconds(15)
near(assert(t.holder_k(dark_beaker)), T20C, 0.3, "an unpowered heater heats nothing")
