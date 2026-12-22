local conduit_matter = require("@helpers/conduit_matter")
local conduit_channels = require("@helpers/conduit_channels")

local ui_controls = require("@helpers/ui_controls")

-- The three things you DO to an in-line machine that are not gas:
-- open its panel, put a wrench to it, and cut its power.
--
-- flow_devices_test.luau proves what each machine does with the air.
-- This is about the surfaces -- which of them answers a hand and which
-- answers a window, what a wrench is told when the machine is running,
-- and what a pump does on a branch nothing is feeding.

local function said(p, line)
    for _, m in ipairs(t.messages(p)) do
        if m == line then
            return true
        end
    end
    return false
end

local function walk(p, dir)
    t.move(p, dir)
    t.run_ticks(5)
end

local function lying_at(x, y, id)
    for _, item in ipairs(t.items_at(x, y)) do
        if item == id then
            return true
        end
    end
    return false
end

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

local function moles(kpa: number, m3: number)
    return kpa * 1000.0 * m3 / (8.314 * 293.15)
end

local PIPE_M3 = 0.070
local PORT_M3 = 0.200

-- ---------------------------------------------------------------
-- ONE GESTURE, TWO MEANINGS.
--
-- tg's manual valve and its digital twin are the same subtype doing
-- the same thing to gas, and differ in one line: the digital one turns
-- on the `ALLOW_SILICON` flag the manual one carries a comment about
-- deliberately withholding ("Intentionally no allow_silicon flag",
-- valve.dm:13 vs 86). That is a design statement -- the manual valve is
-- the atmospherics component nobody can operate from a chair -- and
-- keeping it means keeping the asymmetry at the click.
--
-- So an empty hand means two different things, exactly as it does in
-- tg: `interact()` on a valve starts the wheel turning (valve.dm:63),
-- `interact()` on a machine with an interface opens it (pump.dm:68).
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "two valves",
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
                "#############",
                "#.....a....g#",
                "#...........#",
                "#############",
            ],
            items: [(6, 1, "pipe")],
            // Two mains that never touch: the manual valve's on row 1, the
            // digital one's on row 2, x ranges disjoint so no length of either
            // is ever adjacent to a length of the other.
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 7, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 10, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 11, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 11, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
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
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [(3, 2, "player_spawn"), (3, 1, "manual_valve"), (9, 2, "digital_valve"), (6, 1, "apn")],
        ),
    ],
    roof: [
        ".............",
        ".............",
        ".............",
        ".............",
    ],

)]==],
    7
)

local p = t.join()
t.tick()
assert(assert(t.structure_at(9, 2)).id == "digital_valve", "the map stood one there")
assert(assert(t.structure_at(9, 2)).state == "shut", "shut, like its twin")

-- The manual valve: no window at all, and a wheel that takes tg's
-- second.
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "manual_valve")))
t.tick()
assert(t.ui(p) == nil, "a manual valve has no panel to open")
assert(assert(t.structure_at(3, 1)).state == "shut", "and a second is a second")
t.run_seconds(1.5)
assert(assert(t.structure_at(3, 1)).state == "open", "then the wheel is over")
assert(said(p, "The manual valve is open."), "and it says where it landed")

-- Lengthen the digital valve's west main by one length, so the two
-- sides of it hold different pressures and fusing them is visible.
walk(p, "east")
walk(p, "east")
walk(p, "east")
t.click(p, 6, 1, assert(t.target_at(p, 6, 1, "pipe")))
t.run_ticks(2)
t.click_tile(p, 6, 2, -14, 14)
t.run_seconds(1.5)
assert(conduit_channels.at(6, 2, "pipe") == "l3", "the west main is three lengths now")
t.drop(p)
t.run_ticks(2)

local WEST_M3 = 3 * PIPE_M3 + PORT_M3
local EAST_M3 = 2 * PIPE_M3 + PORT_M3
local west = assert(conduit_matter.pressure(7, 2))
local east = assert(conduit_matter.pressure(11, 2))
assert(east > west + 10.0, "the two sides differ: " .. west .. " / " .. east)
local level = (moles(west, WEST_M3) + moles(east, EAST_M3))
    / (WEST_M3 + EAST_M3)
    * (8.314 * 293.15)
    / 1000.0

-- The digital valve: a panel, and no wheel. Same machine, same words
-- for its two positions -- they come out of its own content file --
-- and it throws on the command rather than a second later.
walk(p, "east")
walk(p, "east")
walk(p, "east")
t.click(p, 9, 2, assert(t.target_at(p, 9, 2, "digital_valve")))
t.tick()
local panel = ui_controls.record(assert(t.ui(p)))
assert(panel, "a digital valve answers an empty hand with a panel")
assert(
    panel.document == "script"
        and ui_controls.record(panel.data).kind == "pipe"
        and ui_controls.record(panel.data).machine == "digital_valve",
    "the pack pipe panel document"
)
assert(ui_controls.record(ui_controls.live(panel).on).value == false, "starts shut")
assert(ui_controls.node(p, "/toggle/on/state").text == "Shut", "labeled as a valve, shut")
assert(ui_controls.node(p, "/toggle/on/switch").text == "Open", "and offers Open")

ui_controls.toggle(p, "on")
t.run_ticks(2)
assert(assert(t.structure_at(9, 2)).state == "open", "no wheel: it throws on the command")
assert(
    t.ledger_has("MachineToggled", "digital valve", "Script"),
    "and opening a main from a panel is on the record"
)

-- It is still a VALVE: open, it does not pump, it fuses. The two mains
-- become one body of gas and settle where their volumes say.
t.run_seconds(2)
near(
    assert(conduit_matter.pressure(7, 2)),
    assert(conduit_matter.pressure(11, 2)),
    0.5,
    "both ends of one net read alike"
)
near(assert(conduit_matter.pressure(7, 2)), level, 2.0, "and read what the volumes say they should")

-- ---------------------------------------------------------------
-- A PUMP ON A DEAD BRANCH.
--
-- tg's binary base draws idle power (binary_devices.dm:5-6) and every
-- powered device in the family opens `process_atmos` with `if(!on ||
-- !is_operational) return`. Nobody ran cable into this room, so the
-- pump is a length of pipe with a switch on it.
--
-- (The other half of this, a panel gating the pump's load class off
-- mid-job and the pump picking the line back up when the power returns,
-- is sim/tests/flow.rs -- it needs a wired grid to shed.)
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "dead branch",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "########",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            structures: [(4, 2, "player_spawn"), (3, 1, "pump")],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],
)]==],
    7
)

local d = t.join()
t.tick()
t.run_seconds(3)

t.click(d, 3, 1, assert(t.target_at(d, 3, 1, "pump")))
t.tick()
local dead_live = ui_controls.live(ui_controls.state(d))
assert(
    ui_controls.record(dead_live.powered).value == false,
    "the panel says the mains are not behind it"
)

-- Wind the setpoint up so a working pump would have plenty to do, and
-- throw the switch.
ui_controls.set(d, "target_kpa", 300)
ui_controls.toggle(d, "on")
t.run_ticks(2)
assert(ui_controls.record(ui_controls.live(ui_controls.state(d)).on).value == true, "the switch is on")
assert(
    assert(t.structure_at(3, 1)).state == "off",
    "and the machine is still drawn dead, which is tg's `on &&"
        .. " is_operational` picking the picture"
)

local dead_in = assert(conduit_matter.pressure(1, 1))
local dead_out = assert(conduit_matter.pressure(5, 1))
t.run_seconds(60)
near(assert(conduit_matter.pressure(5, 1)), dead_out, 0.5, "an unpowered pump moves nothing")
near(assert(conduit_matter.pressure(1, 1)), dead_in, 0.5, "out of either end")

-- ---------------------------------------------------------------
-- YOU DO NOT UNBOLT A RUNNING PUMP.
--
-- tg's `can_unwrench` refuses while the machine is on and says why:
-- "You cannot unwrench [src], turn it off first!" (pump.dm:103-107).
-- Here that is the machine's two POSITIONS being two assembly states
-- and the wrench row naming one of them, so the refusal is the one the
-- construction interpreter already writes for a tool used in the wrong
-- state. No new rule, and the same sentence.
--
-- Then the round trip the whole atmospherics kit now has: the machine
-- comes up as a fitting, the run it was interrupting becomes whole
-- again, and bolting the fitting back down parts the run once more.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "unbolting",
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
                "########",
                "#......#",
                "#...a.g#",
                "########",
            ],
            items: [(4, 2, "wrench")],
            // The pump replaces the center length; taking it up leaves a real
            // gap until an engineer lays a replacement.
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
            ],
            structures: [(4, 2, "player_spawn"), (3, 1, "pump"), (4, 2, "apn")],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],

)]==],
    7
)

local w = t.join()
t.tick()
assert(conduit_matter.pressure(3, 1) == nil, "no net claims the tile the machine is on")

-- Switch it on through its panel, then pick the wrench up.
t.click(w, 3, 1, assert(t.target_at(w, 3, 1, "pump")))
t.tick()
ui_controls.toggle(w, "on")
t.run_ticks(2)
assert(assert(t.structure_at(3, 1)).state == "running", "the pump is running")

t.click(w, 4, 2, assert(t.target_at(w, 4, 2, "wrench")))
t.run_ticks(2)
assert(t.hands(w).held == "wrench", "wrench in hand")

local _ = t.messages(w)
t.click(w, 3, 1, assert(t.target_at(w, 3, 1, "pump")))
t.run_seconds(2.5)
assert(said(w, "The pump must be off first."), "the refusal names the state the job wants")
assert(assert(t.structure_at(3, 1)).id == "pump", "and the pump is still bolted down")

-- The panel is still open and still in reach, so the switch is right
-- there -- which is the whole point of it being a windowed machine.
ui_controls.toggle(w, "on")
t.run_ticks(2)
assert(assert(t.structure_at(3, 1)).state == "off", "switched off")

t.click(w, 3, 1, assert(t.target_at(w, 3, 1, "pump")))
t.run_ticks(1)
assert(t.structure_at(3, 1) ~= nil, "one tick in, it is still bolted down")
t.run_seconds(2.5)
assert(t.structure_at(3, 1) == nil, "and two seconds in, it is up")
assert(conduit_channels.at(3, 1, "pipe") == "", "and no hidden center length reappeared")
near(
    assert(conduit_matter.pressure(1, 1)),
    assert(conduit_matter.pressure(5, 1)),
    0.5,
    "which is one main from end to end now"
)

-- What came up is a FITTING -- and not necessarily lying where the
-- machine stood. Taking a machine out of a charged line hands its tile
-- back to the run, and the gas that rushes in shoves loose things
-- downwind (sim/wind.rs). So look for it AROUND the tile, which is
-- also what the engineer who just did it has to do.
local fx, fy = nil, nil
for dx = -1, 1 do
    for dy = -1, 1 do
        if lying_at(3 + dx, 1 + dy, "pump_fitting") then
            fx, fy = 3 + dx, 1 + dy
        end
    end
end
assert(fx, "the machine came up as a fitting")

-- Put it back. Pick it up in the free hand, carry it onto the tile,
-- and step off before wrenching: a machine needs the deck clear, where
-- a fitting hides under it.
t.swap_hands(w)
t.click(w, fx, assert(fy), assert(t.target_at(w, fx, assert(fy), "pump_fitting")))
t.run_ticks(2)
assert(t.hands(w).held == "pump_fitting", "the fitting is in hand")
walk(w, "north")
walk(w, "west")
t.drop(w)
t.run_ticks(2)
assert(lying_at(3, 1, "pump_fitting"), "dropped back over the run")
walk(w, "south")

t.swap_hands(w)
t.click(w, 3, 1, assert(t.target_at(w, 3, 1, "pump_fitting")))
t.run_seconds(2.5)
assert(t.structure_at(3, 1) ~= nil, "the machine is standing again")
assert(assert(t.structure_at(3, 1)).id == "pump", "and it is the same machine")
assert(assert(t.structure_at(3, 1)).state == "off", "a machine you just bolted down is off")
t.run_seconds(1)
assert(conduit_matter.pressure(3, 1) == nil, "and the run is parted again: the tile belongs to the machine")
