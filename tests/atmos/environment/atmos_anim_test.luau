local ui_controls = require("@helpers/ui_controls")

-- What atmospherics machinery LOOKS like while it is working, as a
-- player standing in the room sees it.
--
-- The other specs in this directory ask what the gas did. This one asks
-- what the room told you, which for a valve is a different question with
-- a different answer for about a second and a half.
--
-- tg draws a worked valve in two independent motions, and the whole
-- point of this file is that they are independent
-- (components/binary_devices/valve.dm):
--
--   * `interact()` flicks the turn the instant your click lands
--     (valve.dm:67 -> `update_icon_nopipes(TRUE)`, valve.dm:24-29),
--   * and sets a ONE SECOND timer that will actually move the gas
--     (valve.dm:70 -> `finish_interact` -> `set_open`).
--
-- The art runs 1.4 seconds (`mvalve_01`, five frames of `2,2,2,2,6`).
-- So there is a stretch in the middle where the valve is open, the gas
-- is already crossing, and the wheel is still visibly moving. That is
-- not a bug to be tidied up: `flick()` is cosmetic and the timer is the
-- mechanism, and the engine copies tg's numbers rather than reconciling
-- them.
--
-- Every sprite name asserted below comes from a TfS content file --
-- `structures/manual_valve.luau`'s `moving_sprites`. The engine has
-- never heard of any of them, which is the property this spec is really
-- guarding.

-- ---------------------------------------------------------------
-- A VALVE YOU CAN SEE TURNING.
--
-- One main, one valve, one crewman standing under it.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "a valve to watch",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#..a.g#",
                "#######",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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
            structures: [(3, 2, "player_spawn"), (3, 1, "manual_valve"), (3, 2, "apc")],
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

local p = t.join()
t.tick()

local valve = assert(t.structure_at(3, 1))
assert(valve.id == "manual_valve", "the map stood a valve on the main")
assert(valve.state == "shut", "and tg's valve ships shut")
assert(
    valve.sprite == "valve_shut_ew",
    "wearing the east-west picture, because it lies across an east-west run: "
        .. tostring(valve.sprite)
)

-- Click it. The wheel starts moving IMMEDIATELY -- before anything has
-- happened to the gas, which is the half of tg's behavior that makes an
-- atmospherics valve feel like a commitment rather than a toggle.
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "manual_valve")))
t.run_ticks(1)

local turning = assert(t.structure_at(3, 1))
assert(
    turning.sprite == "valve_opening_ew",
    "the wheel is turning on the click: " .. tostring(turning.sprite)
)
assert(turning.state == "shut", "and the gas has not moved yet")

-- One second in: tg's timer fires, the valve is open, the two runs are
-- one body of gas. The picture is STILL the turn -- four tenths of a
-- second of animation left to play over a machine that has already
-- changed. A repaint that wrote the resting picture here would cut the
-- wheel off mid-swing.
t.run_seconds(1.0)
local mid = assert(t.structure_at(3, 1))
assert(mid.state == "open", "a second is a second, and then it is open")
assert(
    mid.sprite == "valve_opening_ew",
    "and the wheel is still turning after the gas is through: " .. tostring(mid.sprite)
)

-- The rest of the art plays out and the valve comes to rest.
t.run_seconds(0.6)
local rest = assert(t.structure_at(3, 1))
assert(rest.state == "open")
assert(
    rest.sprite == "valve_open_ew",
    "and settles on the position it traveled to: " .. tostring(rest.sprite)
)

-- ---------------------------------------------------------------
-- SHUTTING IT PLAYS THE OTHER PICTURE.
--
-- tg ships `mvalve_01` and `mvalve_10` as two different animations, and
-- so does the content file: a valve closing does not look like a valve
-- opening played backwards, it looks like its own art.
-- ---------------------------------------------------------------
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "manual_valve")))
t.run_ticks(1)
assert(
    assert(t.structure_at(3, 1)).sprite == "valve_closing_ew",
    "the other direction is its own picture: " .. tostring(assert(t.structure_at(3, 1)).sprite)
)

-- And a second click during the turn is nothing at all -- not a cancel,
-- not a queue, not a second turn. tg refuses every interaction while
-- `switching` is set (valve.dm:65-66).
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "manual_valve")))
t.run_seconds(2.0)
local shut = assert(t.structure_at(3, 1))
assert(shut.state == "shut", "it shut once, and stayed shut")
assert(shut.sprite == "valve_shut_ew", "resting again: " .. tostring(shut.sprite))

-- ---------------------------------------------------------------
-- A RUNNING PUMP IS A LOOP, AND A LOOP IS NOT AN EVENT.
--
-- tg's `pump_on-1` is five frames that cycle forever. Nothing about it
-- is server state: the sprite NAME changes when the machine is switched
-- on and never again, and the frames are the client's business. So the
-- assertion is that the pump wears its running picture and simply keeps
-- wearing it -- if a loop ever started needing an anchor, this is where
-- it would show up as the name drifting.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "a pump to watch",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#..a.g#",
                "#######",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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
            structures: [(3, 2, "player_spawn"), (3, 1, "pump"), (3, 2, "apc")],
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

local q = t.join()
t.tick()

local pump = assert(t.structure_at(3, 1))
assert(pump.id == "pump", "the map stood a pump on the main")
assert(pump.state == "off", "and tg's pump ships off")
assert(pump.sprite == "pump_off_e", "dark: " .. tostring(pump.sprite))

-- The pump wears a panel rather than a wheel, so a hand on it opens the
-- window instead of switching it (tg's `interact()` on a pump is
-- `ui_interact`, pump.dm:68) and the switch is thrown there.
t.click(q, 3, 1, assert(t.target_at(q, 3, 1, "pump")))
t.tick()
assert(t.ui(q), "a pump answers an empty hand with a panel")
ui_controls.toggle(q, "on")
t.run_ticks(2)

local running = assert(t.structure_at(3, 1))
assert(running.state == "running", "the switch throws")
assert(
    running.sprite == "pump_on_e",
    "and the pump wears its running body: " .. tostring(running.sprite)
)

-- Twenty seconds later it is wearing exactly the same name. The five
-- frames are the client's clock, not the sim's.
t.run_seconds(20)
assert(
    assert(t.structure_at(3, 1)).sprite == "pump_on_e",
    "a loop needs no anchor and never changes its name"
)
