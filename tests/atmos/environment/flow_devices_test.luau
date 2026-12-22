local conduit_matter = require("@helpers/conduit_matter")
local conduit_channels = require("@helpers/conduit_channels")

local ui_controls = require("@helpers/ui_controls")

-- The rest of tg's in-line roster, by what each one does to the gas.
--
-- atmos_devices_test.luau covers the two machines that teach the shape:
-- a valve is topology, a pump moves air uphill and stops at its
-- setpoint. These four are the ones that are interesting BECAUSE they
-- are not that -- a pump with no notion of arriving, a gate that will
-- only ever run downhill, a valve that watches the wrong side of
-- itself, and a limiter you can defeat with a multitool and then
-- breathe the consequences of.


-- The two volumes everything here is priced in: a length of pipe is
-- tg's 70 L, a device port its 200 L component mixture.
local PIPE_M3 = 0.070
local PORT_M3 = 0.200

local function net_m3(lengths: number, ports: number)
    return lengths * PIPE_M3 + ports * PORT_M3
end

local function moles(kpa: number, m3: number)
    return kpa * 1000.0 * m3 / (8.314 * 293.15)
end

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. a .. " vs " .. b)
end

-- ---------------------------------------------------------------
-- A VOLUME PUMP HAS NO NOTION OF ARRIVING.
--
-- The sharpest way to say what tg's volumetric pump IS: stand one
-- beside a pressure pump, give both the same two mains at the same
-- pressure, switch both on, and watch them disagree completely.
--
-- The pump is already finished before it starts. Its setpoint is
-- one atmosphere and its output main is at one atmosphere, so the
-- delta is zero and a machine that works to a pressure has nothing to
-- do (pump.dm's `pump_gas_to`).
--
-- The volume pump never asks. It moves `transfer_rate / air1.volume` of
-- its input port every pass and keeps moving it (volume_pump.dm:90-92),
-- so it empties its own supply into a main that was already full and
-- ends with twice the pressure it started with. That is the machine you
-- transfer a tankful with, and this is why it is not simply "a pump".
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "two pumps",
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
                "#..........g#",
                "#..a........#",
                "#############",
            ],
            // Two mains that never touch: the pressure pump's on row 1, the
            // volumetric one's on row 2, with the x ranges disjoint so no
            // length of one is ever adjacent to a length of the other.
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
            structures: [(3, 2, "player_spawn"), (3, 1, "pump"), (9, 2, "volume_pump"), (3, 2, "apn")],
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

assert(assert(t.structure_at(9, 2)).id == "volume_pump", "the map stood one there")
assert(assert(t.structure_at(9, 2)).state == "off", "and tg's ships off")

local IN_M3 = net_m3(2, 1)
local OUT_M3 = net_m3(2, 1)
local pressure_in = assert(conduit_matter.pressure(1, 1))
local pressure_out = assert(conduit_matter.pressure(5, 1))
local volume_in = assert(conduit_matter.pressure(7, 2))
local volume_out = assert(conduit_matter.pressure(11, 2))
assert(pressure_in > 90.0, "all four mains open the shift charged")
assert(volume_out > 90.0)
local books = moles(volume_in, IN_M3) + moles(volume_out, OUT_M3)

-- Both on, through the panel every machine with a dial on it wears.
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "pump")))
t.tick()
ui_controls.toggle(p, "on")
t.run_ticks(2)
assert(assert(t.structure_at(3, 1)).state == "running", "the pressure pump is on")

for _ = 1, 6 do
    t.move(p, "east")
    t.run_ticks(5)
end
t.click(p, 9, 2, assert(t.target_at(p, 9, 2, "volume_pump")))
t.tick()
local panel = ui_controls.record(assert(t.ui(p)))
assert(panel, "a volume pump wears the pack pipe panel")
local rate = ui_controls.record(assert(ui_controls.live(panel).rate_lps, "with a rate knob, not a pressure one"))
assert(rate.kind == "number", "the rate is a numeric dial")
near(ui_controls.number(rate.value), 200.0, 0.001, "MAX_TRANSFER_RATE out of the box")
ui_controls.toggle(p, "on")
t.run_ticks(2)
assert(assert(t.structure_at(9, 2)).state == "running", "and it is on")

t.run_seconds(60)

-- The pressure pump: nothing, in either direction, forever. It is not
-- broken and it is not off -- it has arrived.
near(assert(conduit_matter.pressure(5, 1)), pressure_out, 1.0, "a pump at its setpoint has finished")
near(assert(conduit_matter.pressure(1, 1)), pressure_in, 1.0, "and takes nothing from its supply")

-- The volume pump: its supply is empty and its delivery main is at
-- twice an atmosphere, because nothing in this machine ever said stop.
assert(
    assert(conduit_matter.pressure(11, 2)) > 180.0,
    "the volumetric pump kept going past one atmosphere: " .. assert(conduit_matter.pressure(11, 2))
)
assert(
    assert(conduit_matter.pressure(7, 2)) < 10.0,
    "and it did it by emptying its own supply: " .. assert(conduit_matter.pressure(7, 2))
)
local after = moles(assert(conduit_matter.pressure(7, 2)), IN_M3)
    + moles(assert(conduit_matter.pressure(11, 2)), OUT_M3)
assert(
    math.abs(after - books) < books * 0.02,
    "every mole came out of the supply main, not out of nowhere: "
        .. books
        .. " mol -> "
        .. after
        .. " mol"
)

-- ---------------------------------------------------------------
-- THE LIMITERS, AND WHAT DEFEATING THEM COSTS.
--
-- A multitool disables the pump's pressure limits (tg's
-- `multitool_act`, volume_pump.dm:162-170) and the machine starts
-- leaking: a tenth of every parcel it moves goes into the room instead
-- of down the pipe (VOLUME_PUMP_LEAK_AMOUNT, volume_pump.dm:97-101).
--
-- The proof is the books. With the limiters engaged, everything that
-- leaves the supply main arrives in the delivery main and the two sums
-- agree. With them defeated they stop agreeing, and the difference is
-- in the room -- which is exactly the sentence an engineer standing
-- next to one needs to understand about it.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "overclocked",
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
            items: [(4, 2, "multitool")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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
            structures: [(4, 2, "player_spawn"), (3, 1, "volume_pump"), (4, 2, "apn")],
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

local q = t.join()
t.tick()
t.run_seconds(2)

local LEAK_IN_M3 = net_m3(2, 1)
local LEAK_OUT_M3 = net_m3(3, 1)
local room_before = assert(t.room_pressure(4, 2))
local supply_before = moles(assert(conduit_matter.pressure(1, 1)), LEAK_IN_M3)
local held = supply_before + moles(assert(conduit_matter.pressure(5, 1)), LEAK_OUT_M3)

-- Defeat the limiters. A multitool in hand and a click on the machine:
-- tg makes this a TOOL act rather than a button on the panel, because
-- somebody has to physically get at the mechanism.
t.click(q, 4, 2, assert(t.target_at(q, 4, 2, "multitool")))
t.run_ticks(2)
assert(t.hands(q).held == "multitool", "the multitool is in hand")
local _ = t.messages(q)
t.click(q, 3, 1, assert(t.target_at(q, 3, 1, "volume_pump")))
t.run_ticks(2)
assert(
    table.find(
        t.messages(q),
        "You disable the volumetric pump's pressure limits. It starts to hiss."
    ) ~= nil,
    "defeating the limiters announces itself"
)
assert(
    t.ledger_has("MachineToggled", "overclocked", "Script"),
    "defeating a safety interlock is an attributed act"
)

-- Now run it. (Switching it on is the panel's job, and the panel needs
-- an empty hand to open -- so put the tool down first.)
t.drop(q)
t.run_ticks(2)
t.click(q, 3, 1, assert(t.target_at(q, 3, 1, "volume_pump")))
t.tick()
assert(
    ui_controls.record(ui_controls.live(ui_controls.state(q)).overclocked).value == true,
    "and the panel says limiters are defeated"
)
ui_controls.toggle(q, "on")
t.run_seconds(60)

local supply_after = moles(assert(conduit_matter.pressure(1, 1)), LEAK_IN_M3)
local left = supply_after + moles(assert(conduit_matter.pressure(5, 1)), LEAK_OUT_M3)
local moved = supply_before - supply_after
local lost = held - left
assert(moved > 1.0, "the pump moved something to leak out of: " .. moved .. " mol")
-- tg's VOLUME_PUMP_LEAK_AMOUNT is 0.1 of every parcel, and this is that
-- number measured rather than trusted: a tenth of everything that left
-- the supply main never arrived in the delivery main.
near(lost / moved, 0.1, 0.01, "a tenth of every transfer leaks")
assert(
    assert(t.room_pressure(4, 2)) > room_before,
    "and the room the pump is standing in is where it went: "
        .. room_before
        .. " -> "
        .. assert(t.room_pressure(4, 2))
        .. " kPa"
)

-- ---------------------------------------------------------------
-- AN OVERCLOCKED VOLUME PUMP ON A SEALED TILE JAMS AND NOTIFIES.
--
-- With nowhere open to leak into, the executor re-engages limiters,
-- writes the system MachineToggled ledger row, and emits
-- `transfer.jammed` so `content/main.luau` broadcasts the localized
-- jam line to in-FOV viewers and plays the click sound without error.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "overclocked_sealed_jam",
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
                "##########",
                "#.#.#....#",
                "#...#..a.#",
                "#......g.#",
                "##########",
            ],
            items: [(2, 2, "multitool")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (2, 2, "player_spawn"),
                (2, 1, "volume_pump", "running", { "dir": "east" }),
                (7, 2, "apn"),
            ],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
    ],
)]==],
    7
)

local far_viewer = t.join()
t.tick()
-- Walk `far_viewer` around the dividing wall at x=4 into the far room at (7, 1)
-- where (2, 1) is occluded from FOV.
for _ = 1, 5 do
    t.move(far_viewer, "south")
    t.run_ticks(4)
end
for _ = 1, 5 do
    t.move(far_viewer, "east")
    t.run_ticks(4)
end
for _ = 1, 2 do
    t.move(far_viewer, "north")
    t.run_ticks(4)
end

local near_viewer = t.join()
t.run_seconds(2)

-- Pick up the multitool at (2, 2) and overclock the running volume pump on the
-- sealed wall tile (2, 1).
t.click(near_viewer, 2, 2, assert(t.target_at(near_viewer, 2, 2, "multitool")))
t.run_ticks(2)
assert(t.hands(near_viewer).held == "multitool", "multitool is in hand for jam test")
-- Clear pre-jam messages/sounds on both viewers.
local _ = t.messages(near_viewer)
local _ = t.messages(far_viewer)
local _ = t.sounds(near_viewer)
local _ = t.sounds(far_viewer)

t.click(near_viewer, 2, 1, assert(t.target_at(near_viewer, 2, 1, "volume_pump")))
t.run_seconds(2)

assert(#t.script_errors() == 0, "transfer.jammed handler must run without script errors")
assert(
    t.ledger_has("MachineToggled", "overclock", "atmos_device"),
    "sealed-tile jam must record system MachineToggled(overclock)"
)
local near_lines = t.messages(near_viewer)
local far_lines = t.messages(far_viewer)
local near_sounds = t.sounds(near_viewer)
assert(
    table.find(near_lines, "The volumetric pump jams.") ~= nil,
    "in-FOV observer sees the jam line"
)
assert(
    table.find(far_lines, "The volumetric pump jams.") == nil,
    "occluded observer does not see the jam line"
)
assert(
    table.find(near_sounds, "click") ~= nil,
    "transfer.jammed handler plays the click sound"
)
-- Verify limiters re-engaged on the panel.
t.drop(near_viewer)
t.run_ticks(2)
t.click(near_viewer, 2, 1, assert(t.target_at(near_viewer, 2, 1, "volume_pump")))
t.tick()
assert(
    ui_controls.record(ui_controls.live(ui_controls.state(near_viewer)).overclocked).value == false,
    "jam must re-engage limiters"
)

-- ---------------------------------------------------------------
-- A PASSIVE GATE RUNS DOWNHILL AND NEVER UP.
--
-- tg's passive gate "can not transfer low pressure to higher pressure"
-- (passive_gate.dm:5), and that is not a check somewhere -- it is the
-- shape of `release_gas_to`, which never closes more than half the
-- remaining gap in one pass and refuses to open at all without ten kPa
-- of head (gas_mixture.dm:720-742).
--
-- So the gate is put between a charged main and one somebody laid by
-- hand during the shift, which starts empty. Opened, it fills the empty
-- one -- but only to where the two come level by VOLUME, never to the
-- setpoint above that, and never one kPa past its own supply.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "passive gate",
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
                "#a....g#",
                "########",
            ],
            items: [(1, 2, "pipe")],
            conduits: [
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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
            structures: [(1, 2, "player_spawn"), (3, 1, "passive_gate"), (1, 2, "apn")],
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

local g = t.join()
t.tick()
assert(assert(t.structure_at(3, 1)).state == "shut", "a gate opens the shift shut")

-- Run the west half by hand, so the gate's back port has an EMPTY main
-- behind it... and then the charged one is on its front, which is
-- uphill. Nothing may cross.
t.click(g, 1, 2, assert(t.target_at(g, 1, 2, "pipe")))
t.run_ticks(2)
for _, x in ipairs({ 1, 2 }) do
    t.click_tile(g, x, 1)
    t.run_seconds(1.5)
end
assert(conduit_channels.at(2, 1, "pipe") == "l3", "the west main went down")

local WEST_M3 = net_m3(2, 1)
local EAST_M3 = net_m3(3, 1)
local empty = assert(conduit_matter.pressure(2, 1))
local charged = assert(conduit_matter.pressure(5, 1))
assert(empty < 1.0, "a run you laid yourself starts empty")
assert(charged > 90.0, "the mapped one beside it did not")
local gate_books = moles(empty, WEST_M3) + moles(charged, EAST_M3)

-- Open it. The gate faces east -- back port west, front port east --
-- so its input is the EMPTY main and its output the charged one. This
-- is the uphill case, and a gate simply will not.
t.drop(g)
t.run_ticks(2)
for _ = 1, 2 do
    t.move(g, "east")
    t.run_ticks(5)
end
t.click(g, 3, 1, assert(t.target_at(g, 3, 1, "passive_gate")))
t.tick()
assert(t.ui(g), "a gate wears the panel")
ui_controls.toggle(g, "on")
t.run_ticks(2)
assert(assert(t.structure_at(3, 1)).state == "open", "the gate is open")
t.run_seconds(30)
near(assert(conduit_matter.pressure(2, 1)), empty, 0.5, "an open gate pointed uphill moves nothing")
near(assert(conduit_matter.pressure(5, 1)), charged, 0.5, "and its supply never notices")

-- ---------------------------------------------------------------
-- ...AND DOWNHILL, IT STOPS AT LEVEL.
--
-- The same machine the other way round. The charged main is now behind
-- it, so gas runs through -- and stops where the two mains come level
-- by volume, which is BELOW the gate's own setpoint of one atmosphere.
-- A gate is not a pump: the setpoint is a ceiling it may never reach,
-- not a promise.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "downhill gate",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#.....g#",
                "#.....a#",
                "########",
            ],
            items: [(6, 2, "pipe")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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
            structures: [(6, 2, "player_spawn"), (3, 1, "passive_gate"), (6, 2, "apn")],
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
t.click(d, 6, 2, assert(t.target_at(d, 6, 2, "pipe")))
t.run_ticks(2)
for _, x in ipairs({ 5, 6 }) do
    t.click_tile(d, x, 1)
    t.run_seconds(1.5)
end

local SUPPLY_M3 = net_m3(2, 1)
local DELIVERY_M3 = net_m3(3, 1)
local supply = assert(conduit_matter.pressure(1, 1))
local delivery = assert(conduit_matter.pressure(5, 1))
assert(supply > 90.0, "the supply main is the charged one: " .. supply)
assert(
    assert(delivery) < supply - 20.0,
    "and the delivery main, diluted by the pipe just laid onto it, is"
        .. " well below it: "
        .. delivery
)
local downhill_books = moles(supply, SUPPLY_M3) + moles(delivery, DELIVERY_M3)
-- Where the two would sit if they simply became one body of gas: the
-- mark a gate approaches and, because of the ten kPa it needs to open
-- at all, stops a little short of.
local level = downhill_books / (SUPPLY_M3 + DELIVERY_M3) * (8.314 * 293.15) / 1000.0

-- Hands empty to open a panel, exactly as they must be to turn a
-- wheel: a coil of pipe in your hand means you are laying pipe.
t.drop(d)
t.run_ticks(2)
for _ = 1, 2 do
    t.move(d, "west")
    t.run_ticks(5)
end
t.click(d, 3, 1, assert(t.target_at(d, 3, 1, "passive_gate")))
t.tick()
ui_controls.toggle(d, "on")
t.run_ticks(2)
assert(assert(t.structure_at(3, 1)).state == "open", "the gate is open")
t.run_seconds(60)

local settled_out = assert(conduit_matter.pressure(5, 1))
local settled_in = assert(conduit_matter.pressure(1, 1))
assert(settled_out > delivery + 10.0, "gas ran downhill through the gate: " .. settled_out)
assert(
    assert(settled_out) <= settled_in + 0.001,
    "and never once got above its own supply, which is the whole of"
        .. " 'can not transfer low pressure to higher pressure': "
        .. settled_in
        .. " / "
        .. settled_out
)
-- It stops ON level, which is tg's rule read carefully: half the
-- pressure gap across two EQUAL 200 L ports is exactly the amount that
-- levels them, so tg's gate lands on level in one pass too. Here the
-- two sides are whole pipenets of different sizes and the leveling
-- amount is what the arithmetic is written in (see release.rs).
near(settled_out, level, 1.0, "the two mains came level")
near(settled_in, level, 1.0, "from both sides at once")
assert(
    assert(settled_out) < 101.325,
    "and stopped BELOW the gate's own setpoint: a target is a ceiling"
        .. " here, never a promise: "
        .. settled_out
)
local downhill_after = moles(settled_in, SUPPLY_M3) + moles(settled_out, DELIVERY_M3)
assert(
    math.abs(downhill_after - downhill_books) < downhill_books * 0.02,
    "and the books balance across the gate: "
        .. downhill_books
        .. " mol -> "
        .. downhill_after
        .. " mol"
)
assert(gate_books > 0.0, "the uphill books were readable too")

-- ---------------------------------------------------------------
-- A PRESSURE VALVE WATCHES THE SIDE IT IS NOT FEEDING.
--
-- The gate above tests its OUTPUT and holds a line at a pressure. This
-- tests its INPUT and does nothing at all until something upstream
-- goes over the setpoint (pressure_valve.dm:181-186), which makes it a
-- relief valve: you plumb one out of a chamber that might let go.
--
-- Armed above the supply's pressure it is inert -- for as long as you
-- like. Wind the trip pressure down under it from the panel and the
-- same valve, in the same position, starts passing gas.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "relief",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#.....g#",
                "#.....a#",
                "########",
            ],
            items: [(6, 2, "pipe")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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
            structures: [(6, 2, "player_spawn"), (3, 1, "pressure_valve"), (6, 2, "apn")],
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

local v = t.join()
t.tick()
t.click(v, 6, 2, assert(t.target_at(v, 6, 2, "pipe")))
t.run_ticks(2)
for _, x in ipairs({ 5, 6 }) do
    t.click_tile(v, x, 1)
    t.run_seconds(1.5)
end
t.drop(v)
t.run_ticks(2)
for _ = 1, 2 do
    t.move(v, "west")
    t.run_ticks(5)
end

local relief_in = assert(conduit_matter.pressure(1, 1))
local relief_out = assert(conduit_matter.pressure(5, 1))
assert(relief_in > 90.0, "the supply is charged: " .. relief_in)
assert(
    assert(relief_out) < relief_in - 20.0,
    "and the delivery main, diluted by the pipe just laid onto it, is"
        .. " well below it: "
        .. relief_out
)

t.click(v, 3, 1, assert(t.target_at(v, 3, 1, "pressure_valve")))
t.tick()
local relief_panel = ui_controls.record(assert(t.ui(v)))
local relief_target = ui_controls.record(assert(ui_controls.live(relief_panel).target_kpa, "pressure valve target dial"))
assert(ui_controls.node(v, "/set/target_kpa/label").text == "Trip pressure", "labeled as trip pressure")
near(ui_controls.number(relief_target.max), 10132.5, 0.001, "tg's ONE_ATMOSPHERE * 100")

-- Arm it, trip pressure well above the supply. Nothing crosses, because
-- nothing upstream is over the line.
ui_controls.set(v, "target_kpa", 400)
ui_controls.toggle(v, "on")
t.run_ticks(2)
assert(assert(t.structure_at(3, 1)).state == "armed", "the valve is armed")
t.run_seconds(30)
near(assert(conduit_matter.pressure(5, 1)), relief_out, 0.5, "armed above its input, it passes nothing")
near(assert(conduit_matter.pressure(1, 1)), relief_in, 0.5, "and holds the supply where it was")

-- Wind the trip pressure under the supply. Same valve, same position,
-- and now it relieves.
ui_controls.set(v, "target_kpa", 50)
t.run_seconds(60)
assert(
    assert(conduit_matter.pressure(5, 1)) > relief_out + 10.0,
    "under its input, the same valve opens: " .. assert(conduit_matter.pressure(5, 1))
)
assert(
    assert(conduit_matter.pressure(1, 1)) < relief_in,
    "and the supply is what paid for it: " .. assert(conduit_matter.pressure(1, 1))
)
assert(
    t.ledger_has("MachineSetpoint", "target_kpa", "Script"),
    "re-dialing a relief valve is an attributed act"
)
