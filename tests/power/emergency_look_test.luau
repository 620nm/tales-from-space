local conduit_channels = require("@helpers/conduit_channels")
local power_window = require("@helpers/power_window")

-- What a fitting on its own cell burns, and what it keeps burning while
-- the world goes on talking to it.
--
-- On its cell a fitting wears the emergency look -- dull amber, a
-- quarter of its reach, three quarters of the cell's level in tenths and
-- never under half (light.dm:67-73, :536-538) -- set once, at the switch
-- (content/lib/light_program.luau, docs/POWER.md). Whether the panel runs
-- on stored power is nothing to a fitting the panel does not feed: it asks
-- its program nothing and its look does not move, as tg's low-power branch
-- supersedes every area effect (light.dm:282-289).
--
-- The room hangs off L3, which the panel does not keep on reserve; the
-- panel keeps L1 alone. Turning L3 off at the panel puts the fitting on
-- its cell with the mains still up, so the panel goes low only later, when
-- the backbone is parted.

local function near(got: number, want: number, tol: number, why: string)
    assert(math.abs(got - want) <= tol, why .. ": " .. got .. " vs " .. want)
end

-- This pack keeps the default 2 s electrical period (the engine's
-- docs/power/pass.md). `pass()` crosses its phase-aligned boundary and
-- one tick past it. Two seconds is exactly 2*rate ticks at every integer
-- rate; read the rate only after boot.
local function pass()
    local every = 2 * t.tick_hz()
    t.run_ticks(every - t.now() % every + 1)
end

local EMERGENCY_AMBER = "#C87A28"

t.world(
    [==[(
    name: "emergency look",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
        'l': (composition: (components: [(component: "station_base")]), fixture: Some(Light)),
    },
    levels: [
        (
            rows: [
                "#########",
                "#G.....o#",
                "#....l..#",
                "#########",
            ],
            structures: [
                (3, 2, "player_spawn"),
                (4, 1, "apn", { "l1_reserve": true }),
            ],
            items: [(3, 2, "wirecutters"), (3, 2, "cable_coil")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l3", kind: "cable", facing: 15),
            ],
            labels: [(4, 1, "Engineering")],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==],
    0
)

local p = t.join()
t.tick()
pass()
pass()

-- The panel's own window, opened with an empty hand, and its L3 port
-- turned to `mode`.
local function room_circuit(mode: string)
    assert(t.hands(p).held == nil, "an empty hand at the panel")
    t.click(p, 4, 1, assert(t.target_at(p, 4, 1)))
    t.tick()
    power_window.port_mode(p, "l3", mode)
    t.tick()
    local port = assert(assert(t.ports_at(4, 1, "power")).channels["l3"])
    assert(port.mode == mode, "the room circuit's port is " .. port.mode)
end

-- How many times the one fitting here has asked its program what to burn.
local function look_runs(): number
    local count = 0
    for _, row in t.ledger_rows("disl_run") do
        if row.slot == "look" then
            count += 1
        end
    end
    return count
end

-- ---------------------------------------------------------------
-- 1. ON THE GRID, in its own tube at its own reach.
-- ---------------------------------------------------------------
local lamp = assert(t.light_at(5, 2))
local TUBE = lamp.color
assert(lamp.lit and TUBE ~= EMERGENCY_AMBER, "the fitting burns its own tube: " .. TUBE)
near(lamp.range, 6.0, 1e-6, "at its full reach")
near(lamp.power, 1.0, 1e-6, "and its full power")

-- ---------------------------------------------------------------
-- 2. ITS ROOM CIRCUIT OFF, ITS CELL PART-SPENT. The pass after the port
--    turns is the switch, and the power it burns is three quarters of
--    the level the cell had then: between the floor and a full cell's.
-- ---------------------------------------------------------------
t.set_store_charge(5, 2, 0.9)
room_circuit("ignore")
pass()

local cell = assert(t.store_at(5, 2))
assert(cell.source == "store", "the fitting is on its own cell: " .. tostring(cell.source))
local panel = assert(t.store_at(4, 1))
assert(panel.fed and not panel.on_reserve, "with the panel still on the mains")
local tenths = math.floor(cell.level * 10 + 0.5)
local on_cell = math.max(0.5, 0.075 * tenths)
assert(on_cell > 0.6 and on_cell < 0.7, "a cell at nine tenths burns between the floor and full: " .. on_cell)
lamp = assert(t.light_at(5, 2))
assert(lamp.lit and lamp.color == EMERGENCY_AMBER, "in dull emergency amber: " .. lamp.color)
near(lamp.range, 1.5, 1e-6, "at a quarter of its reach")
near(lamp.power, on_cell, 1e-6, "at three quarters of its cell's level")
near(assert(lamp.watts), 0, 1e-6, "and bills the grid nothing")
local runs = look_runs()

-- ---------------------------------------------------------------
-- 3. THE PANEL GOES LOW. Part the backbone: the panel goes onto its cell
--    and says so to what it feeds. The fitting burns amber all the same.
-- ---------------------------------------------------------------
t.click(p, 3, 2, assert(t.target_at(p, 3, 2, "wirecutters")))
t.run_ticks(2)
assert(t.hands(p).held == "wirecutters", "cutters in hand")
t.click_conduit(p, 3, 1, assert(t.conduit_instance(3, 1, "power", "l2")))
t.run_seconds(1.5)
assert(conduit_channels.at(3, 1, "power") == "", "the backbone is parted")
pass()
t.run_ticks(2)

assert(assert(t.store_at(4, 1)).on_reserve, "the panel is on its cell")
assert(assert(t.store_at(5, 2)).source == "store", "the fitting is still on its cell")
assert(look_runs() == runs, "with nothing new to ask")
lamp = assert(t.light_at(5, 2))
assert(lamp.lit and lamp.color == EMERGENCY_AMBER, "the cell's amber stands: " .. lamp.color)
near(lamp.range, 1.5, 1e-6, "at the cell's reach, not the tube's")
near(lamp.power, on_cell, 1e-6, "at the power it switched at")

-- ---------------------------------------------------------------
-- 4. THE MAINS BACK, THE ROOM CIRCUIT STILL OFF. The panel comes off its
--    cell; the fitting is on its own cell still.
-- ---------------------------------------------------------------
t.drop(p)
t.run_ticks(2)
t.click(p, 3, 2, assert(t.target_at(p, 3, 2, "cable_coil")))
t.run_ticks(2)
t.click_tile(p, 3, 1)
t.run_seconds(1.5)
assert(conduit_channels.at(3, 1, "power") == "l2", "the backbone is whole again")
pass()
t.run_ticks(2)

assert(not assert(t.store_at(4, 1)).on_reserve, "the panel is off its cell")
assert(assert(t.store_at(5, 2)).source == "store", "the fitting is still on its cell")
assert(look_runs() == runs, "and still has nothing new to ask")
lamp = assert(t.light_at(5, 2))
assert(lamp.color == EMERGENCY_AMBER, "and still amber: " .. lamp.color)
near(lamp.range, 1.5, 1e-6, "at the cell's reach")

-- ---------------------------------------------------------------
-- 5. THE ROOM CIRCUIT BACK. The fitting is on the grid, in its tube, at
--    the tube's reach and power.
-- ---------------------------------------------------------------
t.drop(p)
t.run_ticks(2)
pass()
room_circuit("output")
pass()

assert(assert(t.store_at(5, 2)).source == "grid", "the fitting is back on the grid")
lamp = assert(t.light_at(5, 2))
assert(lamp.lit and lamp.color == TUBE, "in its own tube: " .. lamp.color)
near(lamp.range, 6.0, 1e-6, "at its full reach")
near(lamp.power, 1.0, 1e-6, "and its full power")

-- ---------------------------------------------------------------
-- 6. UNDER THE FLOOR. A cell under two thirds would burn under half at
--    three quarters of its level; the fitting burns half instead.
-- ---------------------------------------------------------------
t.set_store_charge(5, 2, 0.5)
room_circuit("ignore")
pass()

cell = assert(t.store_at(5, 2))
assert(cell.source == "store", "the fitting is on its cell again: " .. tostring(cell.source))
assert(0.75 * cell.level < 0.5, "a cell this low is under the floor: " .. cell.level)
lamp = assert(t.light_at(5, 2))
assert(lamp.lit and lamp.color == EMERGENCY_AMBER, "in amber: " .. lamp.color)
near(lamp.range, 1.5, 1e-6, "at a quarter of its reach")
near(lamp.power, 0.5, 1e-6, "and never under half its power")

local raised = {}
for _, row in ipairs(t.ledger_rows("script_error")) do
    raised[#raised + 1] = tostring(row.file) .. ": " .. tostring(row.why)
end
assert(#raised == 0, "no handler raised: " .. table.concat(raised, " | "))
