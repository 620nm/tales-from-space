local conduit_channels = require("@helpers/conduit_channels")
local conduit_matter = require("@helpers/conduit_matter")
local ui_controls = require("@helpers/ui_controls")

-- Life support power unit (LSPU) and small power cells.
--
-- Covers:
--   1. Per-layer pipe pass-through (layers stay continuous across both sides
--      and never mix with each other).
--   2. Cable pickup on layers 1, 2, and 3.
--   3. Screwdriver panel maintenance, cell insertion/removal, closed-panel
--      cell concealment, and aligned tier + charge-lamp overlays while open.
--   4. Power-over-pipenet fallback priority (direct wire -> UOP -> LSPU
--      direct wire -> LSPU battery), LED state transitions, and cell recharge
--      (including refusing to recharge off upstream emergency reserve).

local function net_moles(x: number, y: number, channel: string): number
    local gas = conduit_matter.gas(x, y, channel)
    assert(gas ~= nil, "expected pipe gas at (" .. x .. ", " .. y .. ") on " .. channel)
    return (gas.n2 or 0.0) + (gas.o2 or 0.0)
end

local function near(a: number, b: number, slack: number, what: string): ()
    assert(math.abs(a - b) < slack, what .. ": " .. tostring(a) .. " vs " .. tostring(b))
end

local function has_overlay(overlays: { string }, want: string): boolean
    for _, name in overlays do
        if name == want then
            return true
        end
    end
    return false
end

local function structure_state(x: number, y: number): string
    local st = assert(t.structure_at(x, y), "expected structure at (" .. x .. ", " .. y .. ")")
    return assert(st.state, "expected state on structure at (" .. x .. ", " .. y .. ")")
end

local function structure_overlays(x: number, y: number): { string }
    local st = assert(t.structure_at(x, y), "expected structure at (" .. x .. ", " .. y .. ")")
    return st.overlays or {}
end

local function pickup(p: number, x: number, y: number, proto: string): ()
    local target = assert(t.target_at(p, x, y, proto), "missing " .. proto)
    t.click(p, x, y, target)
    t.run_ticks(2)
    assert(t.hands(p).held == proto, "expected " .. proto .. " in hand, got " .. tostring(t.hands(p).held))
end

local function drop_held(p: number): ()
    t.drop(p)
    t.run_ticks(2)
    assert(t.hands(p).held == nil, "expected empty hand after drop")
end

-- =========================================================================
-- 1. PER-LAYER PASS-THROUGH + CABLE LAYERS 1/2/3 + PANEL & CELL OVERLAYS
-- =========================================================================
t.world(
    [==[(
    name: "lspu topology, layers and maintenance",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "##########",
                "#........#",
                "#........#",
                "#G.......#",
                "##########",
            ],
            structures: [
                (3, 2, "player_spawn"),
                (3, 1, "life_support_power_unit", { "dir": "east" }),
                (3, 3, "life_support_power_unit", { "dir": "east" }),
                (5, 3, "life_support_power_unit", { "dir": "east" }),
                (7, 3, "life_support_power_unit", { "dir": "east" }),
                (2, 3, "apn"),
            ],
            items: [
                (3, 2, "screwdriver"),
                (4, 2, "power_cell"),
                (2, 2, "power_cell.tier_5"),
                (3, 2, "wrench"),
            ],
            conduits: [
                // Layer 2: 2 west pipes + 3 east pipes through LSPU at (3, 1)
                (x: 1, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                // Layer 4: 2 west pipes + 2 east pipes through LSPU at (3, 1)
                (x: 2, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 2, y: 2, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 4, y: 2, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),

                // Power cables: L2 from G(1,3) -> APN(2,3) -> LSPU(3,3)
                // L1 from APN(2,3) -> LSPU(5,3); L3 from APN(2,3) -> LSPU(7,3)
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 7, y: 3, conduit: "power", channel: "l3", kind: "cable", facing: 15),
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
    0
)

local p = t.join()
t.tick()
t.run_seconds(3)

-- Per-layer pass-through: L2 west == L2 east, L4 west == L4 east, L2 ~= L4.
local l2_w = net_moles(1, 1, "l2")
local l2_e = net_moles(6, 1, "l2")
local l4_w = net_moles(2, 2, "l4")
local l4_e = net_moles(4, 2, "l4")
near(l2_w, l2_e, 1e-4, "L2 remains one continuous network across LSPU")
near(l4_w, l4_e, 1e-4, "L4 remains one continuous network across LSPU")
assert(math.abs(l2_w - l4_w) > 1.0, "L2 and L4 stay isolated (do not mix): " .. l2_w .. " vs " .. l4_w)

-- LSPU connects to cables on L2, L1, and L3.
assert(structure_state(3, 3) == "powered_ready", "LSPU connects to L2 cable: " .. structure_state(3, 3))
assert(structure_state(5, 3) == "powered_ready", "LSPU connects to L1 cable: " .. structure_state(5, 3))
assert(structure_state(7, 3) == "powered_ready", "LSPU connects to L3 cable: " .. structure_state(7, 3))

-- Unpowered LSPU at (3, 1): screwdriver opens/closes, cell insert/remove,
-- cell hidden when closed, tier + charge overlays shown when open.
assert(structure_state(3, 1) == "unpowered", "bare LSPU starts unpowered: " .. structure_state(3, 1))
assert(#structure_overlays(3, 1) == 0, "closed empty LSPU has no overlays")

pickup(p, 3, 2, "screwdriver")
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "life_support_power_unit")))
t.run_ticks(2)
assert(structure_state(3, 1) == "open_empty", "screwdriver opens empty LSPU: " .. structure_state(3, 1))
local open_empty_overlays = structure_overlays(3, 1)
assert(
    #open_empty_overlays == 1 and has_overlay(open_empty_overlays, "lspu_led_unpowered_ew"),
    "open empty unpowered LSPU overlays only the unpowered LED"
)

drop_held(p)
pickup(p, 4, 2, "power_cell")
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "life_support_power_unit")))
t.run_ticks(2)
assert(t.hands(p).held == nil, "inserting cell empties hand")
assert(structure_state(3, 1) == "open_cell", "LSPU shows open_cell after insertion: " .. structure_state(3, 1))
local open_t1 = structure_overlays(3, 1)
assert(has_overlay(open_t1, "power_cell_tier_1"), "open LSPU overlays tier 1 cell")
assert(has_overlay(open_t1, "power_cell_led_full"), "open LSPU overlays full charge lamp")

-- Close with screwdriver: internal cell must be hidden when closed.
pickup(p, 3, 2, "screwdriver")
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "life_support_power_unit")))
t.run_ticks(2)
t.run_seconds(3)
assert(structure_state(3, 1) == "battery_ready", "closed LSPU with charged cell shows battery_ready: " .. structure_state(3, 1))
assert(#structure_overlays(3, 1) == 0, "closed LSPU strictly hides internal cell overlays")

-- Reopen, remove tier 1 cell by empty-hand click, insert tier 5 cell.
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "life_support_power_unit")))
t.run_ticks(2)
assert(structure_state(3, 1) == "open_cell", "reopening restores open_cell")
assert(has_overlay(structure_overlays(3, 1), "power_cell_tier_1"), "reopening restores cell overlay")

drop_held(p)
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "life_support_power_unit")))
t.run_ticks(2)
assert(t.hands(p).held == "power_cell", "empty-hand click removes seated cell into hand")
assert(structure_state(3, 1) == "open_empty", "removing cell returns open_empty")
local cleared_overlays = structure_overlays(3, 1)
assert(
    #cleared_overlays == 1 and has_overlay(cleared_overlays, "lspu_led_unpowered_ew"),
    "removing cell clears cell overlays and keeps unpowered LED"
)

drop_held(p)
pickup(p, 2, 2, "power_cell.tier_5")
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "life_support_power_unit")))
t.run_ticks(2)
local open_t5 = structure_overlays(3, 1)
assert(has_overlay(open_t5, "power_cell_tier_5"), "tier 5 cell overlays power_cell_tier_5")
assert(has_overlay(open_t5, "power_cell_led_full"), "tier 5 cell overlays full charge lamp")

-- Unwrenching an LSPU with a seated cell drops the fitting and returns the cell cleanly (free hand or deck).
pickup(p, 3, 2, "wrench")
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "life_support_power_unit")))
t.run_seconds(2.5)
assert(t.structure_at(3, 1) == nil, "unwrenched LSPU is removed")
assert(t.target_at(p, 3, 1, "life_support_power_unit_fitting") ~= nil, "unwrenching yields LSPU fitting")
local hands_after = t.hands(p)
local cell_returned = t.target_at(p, 3, 1, "power_cell.tier_5") ~= nil
    or hands_after[1] == "power_cell.tier_5"
    or hands_after[2] == "power_cell.tier_5"
assert(cell_returned, "unwrenching returns seated cell cleanly to free hand or deck")

-- =========================================================================
-- 2. 4-TIER POWER PRIORITY, LED STATES, BATTERY DRAIN & RECHARGE
-- =========================================================================
t.world(
    [==[(
    name: "lspu priority, drain and recharge",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "##############",
                "#G......o....#",
                "#............#",
                "#............#",
                "#G...........#",
                "##############",
            ],
            structures: [
                (6, 2, "player_spawn"),
                // Pump A at (9, 2): direct wire (cuttable) + UOP at (8, 1) + LSPU at (7, 2)
                (7, 2, "life_support_power_unit", { "dir": "east" }),
                (9, 2, "pump", "running", { "dir": "east" }),
                // Independent supply for LSPU via row 4 generator -> cable up to (7, 2)
            ],
            items: [
                (6, 2, "screwdriver"),
                (6, 3, "power_cell"),
                (5, 2, "wirecutters"),
                (5, 3, "cable_coil"),
            ],
            conduits: [
                // Pipe run on L3: (6,2) -> LSPU(7,2) -> (8,2) -> Pump(9,2) -> (10,2)
                (x: 6, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 10, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),

                // Primary circuit from G(1,1) -> UOP(8,1) -> direct wire to Pump(9,2)
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),

                // Separate LSPU grid feed from G(1,4) -> (7,4) -> (7,3) -> LSPU(7,2) on L3
                (x: 1, y: 4, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 2, y: 4, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 3, y: 4, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 4, y: 4, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 5, y: 4, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 6, y: 4, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 7, y: 4, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 7, y: 3, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l3", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
    ],
)]==],
    0
)

local p2 = t.join()
t.tick()
t.run_seconds(3)

-- Install a tier 1 power cell (10 kJ, 500 W) in the LSPU at (7, 2) and close it.
pickup(p2, 6, 2, "screwdriver")
t.click(p2, 7, 2, assert(t.target_at(p2, 7, 2, "life_support_power_unit")))
t.run_ticks(2)
drop_held(p2)
pickup(p2, 6, 3, "power_cell")
t.click(p2, 7, 2, assert(t.target_at(p2, 7, 2, "life_support_power_unit")))
t.run_ticks(2)
pickup(p2, 6, 2, "screwdriver")
t.click(p2, 7, 2, assert(t.target_at(p2, 7, 2, "life_support_power_unit")))
t.run_ticks(2)
drop_held(p2)
t.run_seconds(3)

-- Tier 1 priority: direct wire under pump feeds it; LSPU stays standby (`powered_ready`).
assert(assert(t.structure_at(9, 2)).sprite == "pump_on_e", "pump runs on direct wire")
assert(structure_state(7, 2) == "powered_ready", "LSPU stands ready while pump uses direct wire: " .. structure_state(7, 2))

-- Tier 2 priority: remove direct wire under pump so UOP at (8, 1) feeds it; LSPU still standby.
pickup(p2, 5, 2, "wirecutters")
t.move(p2, "east")
t.run_ticks(5)
t.move(p2, "east")
t.run_ticks(5)
t.click_conduit(p2, 9, 2, assert(t.conduit_instance(9, 2, "power", "l2")))
t.run_seconds(1.5)
assert(conduit_channels.at(9, 2, "power") == "", "direct wire under pump removed")
t.run_seconds(3)
assert(assert(t.structure_at(9, 2)).sprite == "pump_on_e", "pump runs off UOP after direct wire removed")
assert(structure_state(7, 2) == "powered_ready", "LSPU still stands ready while UOP feeds pump: " .. structure_state(7, 2))

-- Tier 3 priority: cut UOP supply at (7, 1) -> pump falls back to LSPU direct wire (`powered_active`).
t.click_conduit(p2, 7, 1, assert(t.conduit_instance(7, 1, "power", "l2")))
t.run_seconds(1.5)
t.run_seconds(3)
assert(assert(t.structure_at(9, 2)).sprite == "pump_on_e", "pump stays running via LSPU direct wire")
assert(structure_state(7, 2) == "powered_active", "LSPU enters powered_active when feeding via grid: " .. structure_state(7, 2))

-- Tier 4 priority: cut LSPU's own grid wire at (7, 3) -> pump runs off LSPU battery (`battery_active`).
t.click_conduit(p2, 7, 3, assert(t.conduit_instance(7, 3, "power", "l3")))
t.run_seconds(1.5)
t.run_seconds(2.5)
assert(assert(t.structure_at(9, 2)).sprite == "pump_on_e", "pump stays running off LSPU battery")
assert(structure_state(7, 2) == "battery_active", "LSPU enters battery_active while discharging: " .. structure_state(7, 2))

-- Let the 10 kJ cell drain completely (equalized pump idles at pipe_device_w = 25 W -> 400 s).
t.run_seconds(410)
assert(assert(t.structure_at(9, 2)).sprite == "pump_off_e", "pump stops once LSPU cell is empty")
assert(structure_state(7, 2) == "unpowered_demand", "LSPU flags unpowered_demand: " .. structure_state(7, 2))

-- Reconnect LSPU grid wire: pump restarts AND LSPU recharges the depleted cell.
drop_held(p2)
t.move(p2, "west")
t.run_ticks(5)
t.move(p2, "west")
t.run_ticks(5)
pickup(p2, 5, 3, "cable_coil")
t.move(p2, "east")
t.run_ticks(5)
t.move(p2, "east")
t.run_ticks(5)
-- Cycle cable coil once (l2 -> l3) and lay at (7, 3) to restore LSPU's L3 feed.
t.use_self(p2)
t.run_ticks(2)
t.click_tile(p2, 7, 3, -14, 14)
t.run_seconds(1.5)
t.run_seconds(3)
assert(assert(t.structure_at(9, 2)).sprite == "pump_on_e", "pump restarts when LSPU grid returns")
assert(structure_state(7, 2) == "powered_active", "LSPU shows powered_active while feeding and recharging: " .. structure_state(7, 2))

-- Recharge for 6s (~3 kJ at 500 W), then cut grid again: the recharged cell keeps the pump running!
t.run_seconds(6)
drop_held(p2)
pickup(p2, 8, 2, "wirecutters")
t.click_conduit(p2, 7, 3, assert(t.conduit_instance(7, 3, "power", "l3")))
t.run_seconds(1.5)
assert(conduit_channels.at(7, 3, "power") == "", "L3 cable cut at (7, 3)")
t.run_seconds(3)
assert(assert(t.structure_at(9, 2)).sprite == "pump_on_e", "recharged cell powers pump after second outage")
assert(structure_state(7, 2) == "battery_active", "LSPU runs on recharged battery: " .. structure_state(7, 2))

-- Open the partially recharged (~30%) LSPU while running: mid-charge LED must draw, not full LED.
drop_held(p2)
t.move(p2, "west")
t.run_ticks(5)
t.move(p2, "west")
t.run_ticks(5)
pickup(p2, 6, 2, "screwdriver")
t.click(p2, 7, 2, assert(t.target_at(p2, 7, 2, "life_support_power_unit")))
t.run_ticks(2)
local mid_overlays = structure_overlays(7, 2)
assert(has_overlay(mid_overlays, "power_cell_tier_1"), "partially charged cell draws body when open")
assert(has_overlay(mid_overlays, "power_cell_led_mid"), "partially charged cell draws mid-charge LED")
assert(not has_overlay(mid_overlays, "power_cell_led_full"), "partially charged cell does not draw full LED")

-- =========================================================================
-- 3. NO RECHARGE FROM UPSTREAM EMERGENCY RESERVE
-- =========================================================================
t.world(
    [==[(
    name: "lspu emergency reserve recharge guard",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "##########",
                "#G.......#",
                "#........#",
                "##########",
            ],
            structures: [
                (5, 2, "player_spawn"),
                (3, 1, "apn", { "l1_reserve": true }),
                (5, 1, "life_support_power_unit", { "dir": "east" }),
                (7, 1, "pump", "running", { "dir": "east" }),
            ],
            items: [
                (5, 2, "screwdriver"),
                (4, 2, "power_cell"),
                (6, 2, "wirecutters"),
                (3, 2, "cable_coil"),
            ],
            conduits: [
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
    ],
)]==],
    0
)

local p3 = t.join()
t.tick()
t.run_seconds(3)

-- Insert a cell in LSPU(5,1), close it, cut L1 at (4,1) so the cell drains completely.
pickup(p3, 5, 2, "screwdriver")
t.click(p3, 5, 1, assert(t.target_at(p3, 5, 1, "life_support_power_unit")))
t.run_ticks(2)
drop_held(p3)
pickup(p3, 4, 2, "power_cell")
t.click(p3, 5, 1, assert(t.target_at(p3, 5, 1, "life_support_power_unit")))
t.run_ticks(2)
pickup(p3, 5, 2, "screwdriver")
t.click(p3, 5, 1, assert(t.target_at(p3, 5, 1, "life_support_power_unit")))
t.run_ticks(2)
drop_held(p3)

-- Cut L1 at (4,1) -> LSPU runs on battery until completely empty.
pickup(p3, 6, 2, "wirecutters")
t.move(p3, "west")
t.run_ticks(5)
t.click_conduit(p3, 4, 1, assert(t.conduit_instance(4, 1, "power", "l1")))
t.run_seconds(1.5)
t.run_seconds(410)
assert(structure_state(5, 1) == "unpowered_demand", "cell fully drained before emergency test")

-- Cut APN's L2 backbone at (2, 1) so APN drops to emergency reserve on L1,
-- then restore L1 at (4, 1). LSPU gets grid power for the pump, but must NOT
-- recharge its empty cell from the APN's emergency reserve.
t.move(p3, "west")
t.run_ticks(5)
t.move(p3, "west")
t.run_ticks(5)
t.click_conduit(p3, 2, 1, assert(t.conduit_instance(2, 1, "power", "l2")))
t.run_seconds(1.5)
drop_held(p3)
pickup(p3, 3, 2, "cable_coil")
t.move(p3, "east")
t.run_ticks(5)
-- Cycle cable coil twice (l2 -> l3 -> l1) and lay L1 at (4, 1).
t.use_self(p3)
t.run_ticks(2)
t.use_self(p3)
t.run_ticks(2)
t.click_tile(p3, 4, 1, -14, 14)
t.run_seconds(1.5)
t.run_seconds(6)
assert(assert(t.structure_at(7, 1)).sprite == "pump_on_e", "pump runs through LSPU on APN emergency feed")

-- Open LSPU panel: drained cell must still be empty (no mid/full LED), proving
-- the LSPU did not drain the APN's emergency reserve to recharge the cell.
drop_held(p3)
t.move(p3, "east")
t.run_ticks(5)
pickup(p3, 5, 2, "screwdriver")
t.click(p3, 5, 1, assert(t.target_at(p3, 5, 1, "life_support_power_unit")))
t.run_ticks(2)
local empty_overlays = structure_overlays(5, 1)
assert(has_overlay(empty_overlays, "power_cell_tier_1"), "drained cell still draws body when open")
assert(not has_overlay(empty_overlays, "power_cell_led_mid"), "drained cell did not recharge off emergency reserve (no mid LED)")
assert(not has_overlay(empty_overlays, "power_cell_led_full"), "drained cell did not recharge off emergency reserve (no full LED)")

-- =========================================================================
-- 4. MAP-PLACED CELL, ACTION HINTS (UNFASTEN/PANEL/CELL), AND LED LIGHTING
-- =========================================================================
t.world(
    [==[(
    name: "lspu placed cell, action hints and dim LED lighting",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "##########",
                "#........#",
                "#........#",
                "#G.......#",
                "##########",
            ],
            structures: [
                (4, 2, "player_spawn"),
                // Pre-loaded tier 4 cell on a finished floor tile (no power cable)
                (4, 1, "life_support_power_unit", { "dir": "east", "cell": "power_cell.tier_4" }),
                // Grid-powered LSPU on L2 cable at (3, 3) with a pump at (5, 3)
                (3, 3, "life_support_power_unit", { "dir": "east" }),
                (5, 3, "pump", "running", { "dir": "east" }),
                // Bare unpowered LSPU with a pump at (8, 1) -> unpowered_demand
                (7, 1, "life_support_power_unit", { "dir": "east" }),
                (8, 1, "pump", "running", { "dir": "east" }),
            ],
            items: [
                (4, 2, "screwdriver"),
                (3, 2, "wrench"),
                (5, 2, "power_cell.tier_2"),
            ],
            conduits: [
                // Grid L2 cable to LSPU(3, 3)
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                // Pipe from LSPU(3, 3) -> Pump(5, 3)
                (x: 4, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                // Pipe from LSPU(7, 1) -> Pump(8, 1)
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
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
    0
)

local p4 = t.join()
t.tick()
t.run_seconds(3)

local function find_hint(player: number, target: any, pack_key: string): any
    for _, hint in t.action_hints(player, target) do
        if ui_controls.label_reference(hint.label, "pack") == pack_key then
            return hint
        end
    end
    return nil
end

local function assert_light(
    x: number,
    y: number,
    want_color: string,
    want_pulse: number,
    label: string
): ()
    local light = assert(t.light_at(x, y), label .. ": expected light at (" .. x .. ", " .. y .. ")")
    assert(light.enabled, label .. ": expected light enabled")
    assert(light.color == want_color, label .. ": expected color " .. want_color .. ", got " .. tostring(light.color))
    assert(light.power > 0 and light.power < 0.35, label .. ": expected dim LED power, got " .. tostring(light.power))
    local pulse = light.pulse_period_s or 0
    near(pulse, want_pulse, 1e-3, label .. ": pulse_period_s")
end

-- Map-placed { "cell": "power_cell.tier_4" } boots closed, concealed, and battery_ready (steady amber glow).
assert(structure_state(4, 1) == "battery_ready", "map-placed cell boots in battery_ready: " .. structure_state(4, 1))
assert(#structure_overlays(4, 1) == 0, "map-placed cell stays concealed while closed")
assert_light(4, 1, "#F0C83C", 0, "battery_ready steady amber")

-- Grid-powered active LSPU at (3, 3) pulses green; unpowered_demand LSPU at (7, 1) pulses red-orange.
assert(structure_state(3, 3) == "powered_active", "grid LSPU feeding pump is powered_active: " .. structure_state(3, 3))
assert_light(3, 3, "#50E85A", 0.4, "powered_active pulsing green")
assert(structure_state(7, 1) == "unpowered_demand", "unpowered LSPU with pump is unpowered_demand: " .. structure_state(7, 1))
assert_light(7, 1, "#E86440", 0.4, "unpowered_demand pulsing red-orange")

-- Hover hints on closed LSPU at (4, 1):
local lspu4 = assert(t.target_at(p4, 4, 1, "life_support_power_unit"))
local open_suggest = assert(find_hint(p4, lspu4, "lunatic/tfs:ui.affordance.open_panel"), "empty hand suggests opening panel")
assert(open_suggest.group == "suggestion", "open_panel is suggested when empty-handed")
local unfasten_suggest = assert(find_hint(p4, lspu4, "lunatic/tfs:ui.affordance.unfasten"), "empty hand suggests Unfasten for wrench")
assert(unfasten_suggest.group == "suggestion", "unfasten is suggested when empty-handed")

-- Wrench hover shows Unfasten as the primary action verb.
pickup(p4, 3, 2, "wrench")
local unfasten_primary = assert(find_hint(p4, lspu4, "lunatic/tfs:ui.affordance.unfasten"), "wrench hover shows Unfasten")
assert(unfasten_primary.group == "action" and unfasten_primary.available, "Unfasten is available primary action with wrench")
drop_held(p4)

-- Screwdriver hover shows Open panel as primary action; clicking opens and reveals pre-placed tier 4 cell.
pickup(p4, 4, 2, "screwdriver")
local open_primary = assert(find_hint(p4, lspu4, "lunatic/tfs:ui.affordance.open_panel"), "screwdriver hover shows Open panel")
assert(open_primary.group == "action" and open_primary.available, "Open panel is available primary action with screwdriver")
t.click(p4, 4, 1, lspu4)
t.run_ticks(2)
assert(structure_state(4, 1) == "open_cell", "screwdriver opens map-placed LSPU")
assert(has_overlay(structure_overlays(4, 1), "power_cell_tier_4"), "opening reveals map-placed tier 4 cell")
assert(has_overlay(structure_overlays(4, 1), "lspu_led_battery_ready_ew"), "opening battery LSPU overlays steady amber LED")
assert_light(4, 1, "#F0C83C", 0, "open_cell steady amber")

local close_primary = assert(find_hint(p4, lspu4, "lunatic/tfs:ui.affordance.close_panel"), "screwdriver hover on open LSPU shows Close panel")
assert(close_primary.group == "action" and close_primary.available, "Close panel is available primary action with screwdriver")
drop_held(p4)

-- Empty hand on open_cell: Remove power cell is primary; LMB removes tier 4 cell into hand.
local remove_primary = assert(find_hint(p4, lspu4, "lunatic/tfs:ui.affordance.remove_cell"), "empty hand on open_cell shows Remove power cell")
assert(remove_primary.group == "action" and remove_primary.available, "Remove power cell is available primary action")
t.click(p4, 4, 1, lspu4)
t.run_ticks(2)
assert(t.hands(p4).held == "power_cell.tier_4", "LMB removes map-placed tier 4 cell into active hand")
assert(structure_state(4, 1) == "open_empty", "LSPU transitions to open_empty after cell removal")
assert(has_overlay(structure_overlays(4, 1), "lspu_led_unpowered_ew"), "unpowered open LSPU overlays steady red LED")
assert_light(4, 1, "#E05A5A", 0, "open_empty steady red")

-- Empty hand on open_empty suggests inserting a power cell; battery+LMB inserts cleanly even standing on-tile.
drop_held(p4)
local insert_suggest = assert(find_hint(p4, lspu4, "lunatic/tfs:ui.affordance.insert_cell"), "empty hand on open_empty suggests Insert power cell")
assert(insert_suggest.group == "suggestion", "insert_cell is suggested on open_empty")

pickup(p4, 5, 2, "power_cell.tier_2")
t.move(p4, "north")
t.run_ticks(5)
local insert_primary = assert(find_hint(p4, lspu4, "lunatic/tfs:ui.affordance.insert_cell"), "battery hover on open_empty shows Insert power cell")
assert(insert_primary.group == "action" and insert_primary.available, "Insert power cell is available primary action with battery")
t.click(p4, 4, 1, lspu4)
t.run_ticks(2)
assert(t.hands(p4).held == nil, "battery+LMB inserts tier 2 cell while standing on-tile")
assert(structure_state(4, 1) == "open_cell", "LSPU returns to open_cell with inserted tier 2 cell")
assert(has_overlay(structure_overlays(4, 1), "power_cell_tier_2"), "inserted tier 2 cell overlays cleanly")

-- Clicking an occupied open bay with a second battery leaves the existing cell seated (bay_occupied).
t.move(p4, "south")
t.run_ticks(5)
pickup(p4, 4, 2, "power_cell.tier_4")
t.click(p4, 4, 1, lspu4)
t.run_ticks(2)
assert(t.hands(p4).held == "power_cell.tier_4", "second battery stays in hand when bay is occupied")
assert(has_overlay(structure_overlays(4, 1), "power_cell_tier_2"), "existing tier 2 cell stays seated")
drop_held(p4)

-- Opening a pulsing grid-powered LSPU at (3, 3) keeps its pulsing green LED and light
-- rather than reverting to unpowered red; closing restores the closed powered_active state.
t.move(p4, "west")
t.run_ticks(5)
pickup(p4, 4, 2, "screwdriver")
t.click(p4, 3, 3, assert(t.target_at(p4, 3, 3, "life_support_power_unit")))
t.run_ticks(2)
assert(structure_state(3, 3) == "open_empty", "screwdriver opens powered_active LSPU")
local open_grid_overlays = structure_overlays(3, 3)
assert(
    #open_grid_overlays == 1 and has_overlay(open_grid_overlays, "lspu_led_powered_active_ew"),
    "open grid-active LSPU overlays blinking green LED"
)
assert_light(3, 3, "#50E85A", 0.4, "open grid-active LSPU keeps pulsing green light")
t.click(p4, 3, 3, assert(t.target_at(p4, 3, 3, "life_support_power_unit")))
t.run_ticks(2)
assert(structure_state(3, 3) == "powered_active", "closing grid-active LSPU restores powered_active")
assert(#structure_overlays(3, 3) == 0, "closing grid-active LSPU clears LED overlay")
assert_light(3, 3, "#50E85A", 0.4, "closed grid-active LSPU keeps pulsing green light")
