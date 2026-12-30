local bench = require("@helpers/grav_bench")
local power_window = require("@helpers/power_window")
local ui_controls = require("@helpers/ui_controls")

-- Gravity battery liquid-helium cryostat (P135.16):
--   1. Dry floor (1 MJ), temperature-dependent capacity curve (up to 50 MJ),
--      warming lowers `store.capacity_j` and vents boil-off vapor, cooling
--      with a helium cryocooler raises `store.capacity_j`, and the power
--      panel streams writable `store.capacity_j`/`store.charge_j` plus the
--      cryostat section.
--   2. A 50 MJ bank heats its helium measurably faster than a 5 MJ bank and
--      deducts heating energy from `store.charge_j`.
--   3. A powered helium cryocooler holds a ~45 MJ bank steady below 4.22 K.
--   4. Cutting power (blackout) halts the cryocooler while heating continues,
--      lowering `store.capacity_j`, broadcasting engineering radio alarms,
--      and recording `last_touched_by` on operator interaction.
--   5. Structural blast damage opens a helium leak, immediately shortens
--      estimated time remaining before quench, broadcasts a leak alarm, and
--      vents helium out of the vessel.
--   6. All four cardinal pipe ports (N/E/S/W, `port_cells = { 1, 5, 7, 3 }`)
--      join the unified 1,000 L canister and pass material between edges.
--   7. Non-helium gas (`n2`) enters the unified canister, heats under charge
--      self-heating, vents on relief overpressure and pipe unbolt, and keeps
--      `store.capacity_j` pinned at the 1 MJ floor.

local FIELD_HELIUM_L = "lunatic/tfs:grav_smes.helium_l"
local FIELD_LEAK_RATE = "lunatic/tfs:grav_smes.leak_rate_l_s"
local FIELD_TIME_LEFT = "lunatic/tfs:grav_smes.time_to_quench_s"
local FIELD_TOUCHED = "lunatic/tfs:grav_smes.last_touched_by"

local function near(got: number, want: number, slack: number, what: string): ()
    assert(
        math.abs(got - want) <= slack,
        what .. ": got " .. tostring(got) .. ", want " .. tostring(want)
    )
end

local function must_vessel(x: number, y: number): SpecMatterVessel
    local vessel = t.vessel_at(x, y, "grav_smes")
    if vessel == nil then
        error("expected grav_smes vessel at (" .. tostring(x) .. ", " .. tostring(y) .. ")")
    end
    return vessel
end

local function must_store(x: number, y: number): SpecStore
    local store = t.store_at(x, y)
    if store == nil then
        error("expected grav_smes store at (" .. tostring(x) .. ", " .. tostring(y) .. ")")
    end
    return store
end

local function must_structure(x: number, y: number): SpecStructureAt
    local structure = t.structure_at(x, y)
    if structure == nil then
        error("expected structure at (" .. tostring(x) .. ", " .. tostring(y) .. ")")
    end
    return structure
end

local function must_target(p: number, x: number, y: number, selector: string): SpecObservedTarget
    local target = t.target_at(p, x, y, selector)
    if target == nil then
        error("expected target " .. selector .. " at (" .. tostring(x) .. ", " .. tostring(y) .. ")")
    end
    return target
end

local function field_number(entity: number, key: string): number
    local value = t.field(entity, key)
    if type(value) ~= "number" then
        error("expected numeric field " .. key .. ", got " .. tostring(value))
    end
    return value
end

local function sum_room_helium(x1: number, y1: number, x2: number, y2: number): (number, number)
    local total_gas = 0.0
    local total_liq = 0.0
    for y = y1, y2 do
        for x = x1, x2 do
            local gas = t.room_gas(x, y)
            if gas ~= nil then
                local gh = gas.helium
                if gh ~= nil then
                    total_gas = total_gas + gh
                end
            end
            local liq = t.room_liquid(x, y)
            if liq ~= nil then
                local lh = liq.helium
                if lh ~= nil then
                    total_liq = total_liq + lh
                end
            end
        end
    end
    return total_gas, total_liq
end

local function count_radio_prefix(prefix: string): number
    local count = 0
    for _, row in t.ledger_rows("SaidRadio") do
        local key = row.key
        if type(key) == "string" and string.sub(key, 1, #prefix) == prefix then
            count = count + 1
        end
    end
    return count
end

local function sum_room_gas(x1: number, y1: number, x2: number, y2: number, substance: string): number
    local total = 0.0
    for y = y1, y2 do
        for x = x1, x2 do
            local gas = t.room_gas(x, y)
            if gas ~= nil then
                local amount = gas[substance]
                if amount ~= nil then
                    total = total + amount
                end
            end
        end
    end
    return total
end

local function vessel_gas_moles(vessel: SpecMatterVessel, substance: string): number
    local row = vessel.contents[substance]
    return if row ~= nil and row.gas ~= nil then row.gas else 0.0
end

-- Build the cryo bay: generator (1, 3) -> L2 -> APN (4, 3) -> L1 ->
-- helium_cryocooler (6, 2) -> L3 pipe (6, 3) -> grav_smes (6, 5) north port cell 1 (6, 4).
-- Player stands at (5, 3), adjacent (Chebyshev <= 1) to APN, cryocooler, and grav_smes (5, 4).
local function build_cryo_bay(blend_temp_k: number): number
    t.world(
        string.format(
            [==[(
    name: "gravity battery cryo bay",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    blends: {
        "cryo_helium": (rows: [
            ("helium", 28106.7306),
        ], temperature_k: %.2f, amount: total),
    },
    levels: [(
        rows: [
            "###########",
            "#.........#",
            "#.........#",
            "#G........#",
            "#.........#",
            "#.........#",
            "#.........#",
            "#.........#",
            "###########",
        ],
        conduits: [
            (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
        ],
        structures: [
            (5, 3, "player_spawn", { "jobs": "engineer" }),
            (4, 3, "apn"),
            (6, 2, "helium_cryocooler", { "pipe": "south" }),
            (6, 5, "grav_smes", "standby", { "blend": "cryo_helium" }),
        ],
    )],
    roof: [
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
    ],
)]==],
            blend_temp_k
        ),
        7
    )
    local p = t.join("engineer")
    t.set_round_flag("lunatic/tfs:breathing", false)
    t.run_seconds(2)
    return p
end

-- ---------------------------------------------------------------------------
-- 1. Dry floor (1 MJ), helium capacity formula, warming lowers capacity +
--    relief boil-off, cryocooler cooling raises capacity, and panel UI.
-- ---------------------------------------------------------------------------
bench.world('(3, 4, "player_spawn", { "jobs": "engineer" }), (5, 4, "grav_smes", "standby")', "")
local p_dry = t.join("engineer")
t.run_seconds(2)
assert(
    must_store(5, 4).capacity_j == 1_000_000,
    "dry gravity battery enforces the 1 MJ floor"
)
bench.open_panel(p_dry, 4, 4)
assert(bench.cryo_view(p_dry).has_helium == false, "dry panel reports no helium")
assert(ui_controls.node(p_dry, "/cryo", t.ui_document(p_dry)) ~= nil, "cryo section renders when dry")
t.ui_close(p_dry)
t.tick()

local p1 = build_cryo_bay(3.0)
local v_cold = must_vessel(6, 5)
local s_cold = must_store(6, 5)
assert(v_cold.volume_l == 1000.0, "gravity battery cryostat is 1,000 L")
assert(v_cold.temp_k > 2.7 and v_cold.temp_k < 4.22, "filled cryostat settles cold: " .. tostring(v_cold.temp_k))
near(
    s_cold.capacity_j,
    bench.expected_capacity_j(v_cold.temp_k, true),
    20_000.0,
    "cold helium capacity matches curve"
)
assert(s_cold.capacity_j > 47_000_000.0, "3 K liquid helium gives ~49 MJ capacity: " .. tostring(s_cold.capacity_j))

-- Open the panel while cold and verify writable capacity/charge + cryo UI nodes.
bench.open_panel(p1, 5, 4)
assert(power_window.row(p1, "store.capacity_j").kind == "number", "capacity_j streams as writable number")
assert(power_window.row(p1, "store.charge_j").kind == "number", "charge_j streams as writable number")
near(power_window.value(p1, "store.capacity_j"), s_cold.capacity_j, 1.0, "panel capacity matches live store")
local cryo_cold = bench.cryo_view(p1)
assert(cryo_cold.has_helium == true, "panel shows filled cryostat")
assert(ui_controls.number(cryo_cold.helium_l) > 500.0, "panel reports helium liters")
assert(ui_controls.node(p1, "/store", t.ui_document(p1)) ~= nil, "store section renders with number rows")
assert(ui_controls.node(p1, "/cryo/list", t.ui_document(p1)) ~= nil, "cryo readout list renders")
t.ui_close(p1)
t.tick()

-- Warm the helium vessel above boiling: capacity drops and relief valve vents vapor.
assert(t.foul_vessel(6, 5, "helium", "gas", 95.0, 3000.0), "thermal load applied to cryostat")
t.run_seconds(12)
local v_warm = must_vessel(6, 5)
local s_warm = must_store(6, 5)
assert(v_warm.temp_k > 4.22 and v_warm.temp_k < 9.2, "warmed helium sits between boil and Tc: " .. tostring(v_warm.temp_k))
assert(
    s_warm.capacity_j < s_cold.capacity_j - 5_000_000.0,
    "warming helium lowers store.capacity_j: " .. tostring(s_warm.capacity_j)
)
near(
    s_warm.capacity_j,
    bench.expected_capacity_j(v_warm.temp_k, true),
    25_000.0,
    "warmed helium capacity matches curve"
)
local relief_gas, relief_liq = sum_room_helium(1, 1, 9, 7)
assert(relief_gas > 10.0, "relief valve vented boil-off helium vapor: " .. tostring(relief_gas))
assert(relief_liq < 1e-3, "relief valve vents vapor only, not liquid: " .. tostring(relief_liq))

-- Power on the helium cryocooler: cooling raises store.capacity_j back up.
-- Relief valve venting can nudge the engineer off (5, 3); step back in reach.
local rx, ry = t.pos(p1)
if rx < 5 then
    t.move(p1, "east")
    t.run_ticks(6)
elseif rx > 5 then
    t.move(p1, "west")
    t.run_ticks(6)
end
if ry < 3 then
    t.move(p1, "south")
    t.run_ticks(6)
elseif ry > 3 then
    t.move(p1, "north")
    t.run_ticks(6)
end
t.click(p1, 6, 2, must_target(p1, 6, 2, "helium_cryocooler"))
t.tick()
ui_controls.toggle(p1, "on")
t.run_ticks(2)
assert(must_structure(6, 2).state == "running", "helium cryocooler runs to recover bank")
t.ui_close(p1)
t.run_seconds(90)

local v_cool = must_vessel(6, 5)
local s_cool = must_store(6, 5)
assert(
    v_cool.temp_k < v_warm.temp_k - 0.8,
    "cryocooler cools warmed helium: " .. tostring(v_warm.temp_k) .. " -> " .. tostring(v_cool.temp_k)
)
assert(
    s_cool.capacity_j > s_warm.capacity_j + 4_000_000.0,
    "cooling helium raises store.capacity_j: " .. tostring(s_warm.capacity_j) .. " -> " .. tostring(s_cool.capacity_j)
)
near(
    s_cool.capacity_j,
    bench.expected_capacity_j(v_cool.temp_k, true),
    100_000.0,
    "re-cooled helium capacity matches curve"
)

-- ---------------------------------------------------------------------------
-- 2. 50 MJ heats helium measurably faster than 5 MJ + self-discharge accounting.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "gravity battery heating rate comparison",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "cryo_2_7k": (rows: [
            ("helium", 28106.7306),
        ], temperature_k: 2.7, amount: total),
    },
    levels: [(
        rows: [
            "###############",
            "#.............#",
            "#.............#",
            "#.............#",
            "#.............#",
            "#.............#",
            "#.............#",
            "#.............#",
            "###############",
        ],
        structures: [
            (7, 7, "player_spawn", { "jobs": "engineer" }),
            (4, 4, "grav_smes", "standby", { "blend": "cryo_2_7k" }),
            (10, 4, "grav_smes", "standby", { "blend": "cryo_2_7k" }),
        ],
    )],
    roof: [
        "...............",
        "...............",
        "...............",
        "...............",
        "...............",
        "...............",
        "...............",
        "...............",
        "...............",
    ],
)]==],
    7
)
local _p2 = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

local s_hi_init = must_store(4, 4)
local s_lo_init = must_store(10, 4)
assert(s_hi_init.capacity_j >= 49_500_000.0, "west bank opens near 50 MJ: " .. tostring(s_hi_init.capacity_j))
assert(s_lo_init.capacity_j >= 49_500_000.0, "east bank opens near 50 MJ: " .. tostring(s_lo_init.capacity_j))

t.set_store_charge(4, 4, 0.85)
t.set_store_charge(10, 4, 0.10)
t.tick()

local hi_t0 = must_vessel(4, 4).temp_k
local lo_t0 = must_vessel(10, 4).temp_k
local hi_j0 = must_store(4, 4).charge_j
local lo_j0 = must_store(10, 4).charge_j

t.run_seconds(60)

local hi_dt = must_vessel(4, 4).temp_k - hi_t0
local lo_dt = must_vessel(10, 4).temp_k - lo_t0
local hi_dj = hi_j0 - must_store(4, 4).charge_j
local lo_dj = lo_j0 - must_store(10, 4).charge_j

assert(hi_dt > 0.25, "42.5 MJ bank warms helium measurably over 60 s: dT=" .. tostring(hi_dt))
assert(lo_dt > 0.01, "5 MJ bank warms helium modestly over 60 s: dT=" .. tostring(lo_dt))
assert(
    hi_dt > lo_dt * 4.0,
    "50 MJ heats helium far faster than 5 MJ: hi=" .. tostring(hi_dt) .. ", lo=" .. tostring(lo_dt)
)
assert(hi_dj > 100_000.0, "heating energy deducts from 50 MJ store.charge_j: dJ=" .. tostring(hi_dj))
assert(
    hi_dj > lo_dj * 4.0,
    "50 MJ self-discharges faster than 5 MJ: hi=" .. tostring(hi_dj) .. ", lo=" .. tostring(lo_dj)
)

-- ---------------------------------------------------------------------------
-- 3 & 4. Cryocooler holds a ~45 MJ bank steady; blackout halts cooler while
--        heating continues, lowers capacity, fires Wrench alarms, and
--        records `last_touched_by`.
-- ---------------------------------------------------------------------------
local p3 = build_cryo_bay(2.8)
t.click(p3, 6, 2, must_target(p3, 6, 2, "helium_cryocooler"))
t.tick()
ui_controls.toggle(p3, "on")
t.run_ticks(2)
assert(must_structure(6, 2).state == "running", "cryocooler running before charging bank")
t.ui_close(p3)
t.tick()

t.set_store_charge(6, 5, 0.90)
t.run_seconds(120)

local hold_t1 = must_vessel(6, 5).temp_k
local hold_s1 = must_store(6, 5)
assert(hold_t1 < 3.6, "cryocooler holds ~45 MJ bank well below boiling: " .. tostring(hold_t1))
assert(
    hold_s1.capacity_j > hold_s1.charge_j,
    "held bank stays below its live capacity limit"
)

t.run_seconds(60)
local hold_t2 = must_vessel(6, 5).temp_k
local hold_s2 = must_store(6, 5)
assert(
    math.abs(hold_t2 - hold_t1) < 0.20,
    "cryocooler equilibrium holds steady across another minute: "
        .. tostring(hold_t1)
        .. " -> "
        .. tostring(hold_t2)
)
assert(hold_t2 < 3.6 and hold_s2.capacity_j > hold_s2.charge_j, "bank stays safely held")

-- Operator panel touch records `last_touched_by` for P135.17 attribution.
bench.open_panel(p3, 5, 4)
power_window.action(p3, "stop")
t.run_ticks(2)
local touched = t.field(hold_s2.target, FIELD_TOUCHED)
assert(type(touched) == "string" and touched ~= "", "panel interaction records last_touched_by")
t.ui_close(p3)
t.tick()

-- Cut power at the APN (blackout): cooler stops, standby heating continues.
t.click(p3, 4, 3, must_target(p3, 4, 3, "apn"))
t.tick()
power_window.toggle(p3, "gates_master")
t.run_seconds(3)
assert(must_structure(6, 2).state == "idle", "blackout stops the cryocooler")

local cut_t = must_vessel(6, 5).temp_k
local cut_cap = must_store(6, 5).capacity_j
local alarms_before = count_radio_prefix("lunatic/tfs:lib.grav_smes_run.alarm_")

t.run_seconds(150)

local blackout_t = must_vessel(6, 5).temp_k
local blackout_cap = must_store(6, 5).capacity_j
local alarms_after = count_radio_prefix("lunatic/tfs:lib.grav_smes_run.alarm_")

assert(
    blackout_t > cut_t + 0.40,
    "blackout does not stop standby heating: " .. tostring(cut_t) .. " -> " .. tostring(blackout_t)
)
assert(
    blackout_cap < cut_cap - 1_000_000.0,
    "warming during blackout lowers store.capacity_j: " .. tostring(cut_cap) .. " -> " .. tostring(blackout_cap)
)
assert(
    alarms_after > alarms_before,
    "shrinking thermal margin broadcasts escalating Wrench radio alarms"
)

-- ---------------------------------------------------------------------------
-- 5. Structural damage opens a helium leak, immediately shortens estimated
--    time left, broadcasts a leak alarm, and vents helium into the room.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "gravity battery damage leak bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "cryo_leak": (rows: [
            ("helium", 28106.7306),
        ], temperature_k: 2.8, amount: total),
    },
    levels: [(
        rows: [
            "#############",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#############",
        ],
        structures: [
            (4, 5, "player_spawn", { "jobs": "engineer" }),
            (6, 5, "grav_smes", "standby", { "blend": "cryo_leak" }),
        ],
    )],
    roof: [
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
    ],
)]==],
    7
)
local p5 = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

t.set_store_charge(6, 5, 0.60)
t.run_seconds(4)

local body5 = must_store(6, 5).target
local he_before = field_number(body5, FIELD_HELIUM_L)
local ttq_before = field_number(body5, FIELD_TIME_LEFT)
local leak_before = field_number(body5, FIELD_LEAK_RATE)
assert(leak_before == 0.0, "intact battery has zero leak rate")
assert(he_before > 800.0, "filled battery starts with ~900 L helium: " .. tostring(he_before))
assert(ttq_before > 300.0, "intact 30 MJ battery has long time to quench: " .. tostring(ttq_before))

local leak_alarms_before = count_radio_prefix("lunatic/tfs:lib.grav_smes_run.alarm_leak")
local blast = t.fire_blast({
    x = 8,
    y = 5,
    radius = 2,
    strength = 65.0,
    falloff = 5.0,
})
assert(not blast.vetoed, "adjacent blast is not vetoed")
t.run_seconds(2)

local leak_after = field_number(body5, FIELD_LEAK_RATE)
local ttq_after = field_number(body5, FIELD_TIME_LEFT)
assert(leak_after >= 1.5, "blast opens minor helium leak (>= 1.5 L/s): " .. tostring(leak_after))
assert(
    ttq_after > 0.0 and ttq_after < ttq_before * 0.75,
    "damage leak immediately shortens estimated time to quench: "
        .. tostring(ttq_before)
        .. " -> "
        .. tostring(ttq_after)
)
assert(
    count_radio_prefix("lunatic/tfs:lib.grav_smes_run.alarm_leak") > leak_alarms_before,
    "damage leak broadcasts Wrench leak alarm"
)

bench.open_panel(p5, 5, 5)
assert(ui_controls.number(bench.cryo_view(p5).leak_rate_l_s) >= 1.5, "panel shows active leak rate")
t.ui_close(p5)

t.run_seconds(30)

local he_after = field_number(body5, FIELD_HELIUM_L)
local leaked_gas, leaked_liq = sum_room_helium(1, 1, 11, 9)
assert(
    he_after < he_before - 25.0,
    "damage leak loses helium over 30 s: " .. tostring(he_before) .. " -> " .. tostring(he_after)
)
assert(
    leaked_gas + leaked_liq > 500.0,
    "leaked helium vents into the bay: " .. tostring(leaked_gas + leaked_liq)
)

-- ---------------------------------------------------------------------------
-- 6. All four cardinal pipe ports (N/E/S/W) connect to the unified canister
--    and pass piped gas straight through from edge to opposite edge.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "gravity battery 4-edge piping bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "n2_feed": (rows: [("n2", 240.0)], temperature_k: 293.15, amount: total),
    },
    levels: [(
        rows: [
            "#############",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#...........#",
            "#############",
        ],
        conduits: [
            (x: 6, y: 4, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            (x: 8, y: 6, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            (x: 6, y: 8, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            (x: 4, y: 6, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
        ],
        structures: [
            (2, 2, "player_spawn", { "jobs": "engineer" }),
            (6, 6, "grav_smes", "standby"),
            (6, 3, "stationary_tank", "anchored", { "blend": "n2_feed" }),
            (9, 6, "stationary_tank", "anchored"),
            (6, 9, "stationary_tank", "anchored"),
            (3, 6, "stationary_tank", "anchored"),
        ],
    )],
    roof: [
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
    ],
)]==],
    7
)
local _p6 = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(4)

local v_center = must_vessel(6, 6)
local n2_center = vessel_gas_moles(v_center, "n2")
local n2_east = vessel_gas_moles(assert(t.vessel_at(9, 6, "stationary_tank")), "n2")
local n2_south = vessel_gas_moles(assert(t.vessel_at(6, 9, "stationary_tank")), "n2")
local n2_west = vessel_gas_moles(assert(t.vessel_at(3, 6, "stationary_tank")), "n2")
assert(n2_center > 10.0, "north port fills unified grav_smes canister: n2=" .. tostring(n2_center))
assert(n2_east > 20.0, "east port receives n2 through unified canister: n2=" .. tostring(n2_east))
assert(n2_south > 20.0, "south port receives n2 straight across from north: n2=" .. tostring(n2_south))
assert(n2_west > 20.0, "west port receives n2 through unified canister: n2=" .. tostring(n2_west))
assert(
    must_store(6, 6).capacity_j == 1_000_000,
    "non-helium gas keeps grav_smes capacity at 1 MJ floor"
)

-- Feed oxygen into the east tank and verify east -> west pass-through too.
assert(t.charge({ x = 9, y = 6 }, "o2", 150.0, { phase = "gas", temperature = 293.15 }), "charge east tank with o2")
t.run_seconds(4)
local o2_center = vessel_gas_moles(must_vessel(6, 6), "o2")
local o2_west = vessel_gas_moles(assert(t.vessel_at(3, 6, "stationary_tank")), "o2")
local o2_north = vessel_gas_moles(assert(t.vessel_at(6, 3, "stationary_tank")), "o2")
local o2_south = vessel_gas_moles(assert(t.vessel_at(6, 9, "stationary_tank")), "o2")
assert(o2_center > 5.0, "east port fills unified canister with o2: " .. tostring(o2_center))
assert(o2_west > 10.0, "west port receives o2 across from east: " .. tostring(o2_west))
assert(o2_north > 10.0 and o2_south > 10.0, "north and south ports also equalize o2")

-- ---------------------------------------------------------------------------
-- 7. Non-helium gas (`n2`) heats from charge self-heating, vents on relief
--    overpressure and pipe unbolting, and keeps capacity at the 1 MJ floor.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "gravity battery non-helium thermal and venting bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "n2_warm": (rows: [("n2", 50.0)], temperature_k: 293.15, amount: total),
        "n2_unbolt": (rows: [("n2", 100.0)], temperature_k: 293.15, amount: total),
    },
    levels: [(
        rows: [
            "################",
            "#..............#",
            "#..............#",
            "#..............#",
            "#..............#",
            "#..............#",
            "#..............#",
            "#..............#",
            "#..............#",
            "################",
        ],
        structures: [
            (9, 5, "player_spawn", { "jobs": "engineer" }),
            (5, 5, "grav_smes", "standby", { "blend": "n2_warm" }),
            (11, 5, "grav_smes", "piped", { "blend": "n2_unbolt" }),
        ],
    )],
    roof: [
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
    ],
)]==],
    7
)
local p7 = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

assert(must_store(5, 5).capacity_j == 1_000_000, "n2-filled battery stays at 1 MJ floor")
t.set_store_charge(5, 5, 1.0)
t.tick()

local n2_t0 = must_vessel(5, 5).temp_k
local n2_j0 = must_store(5, 5).charge_j
t.run_seconds(30)

local n2_t1 = must_vessel(5, 5).temp_k
local n2_j1 = must_store(5, 5).charge_j
assert(n2_t1 > n2_t0 + 2.0, "charge self-heating warms non-helium n2: " .. tostring(n2_t0) .. " -> " .. tostring(n2_t1))
assert(n2_j1 < n2_j0 - 2000.0, "self-heating deducts from store.charge_j on n2 vessel")
assert(must_store(5, 5).capacity_j == 1_000_000, "heated n2 still keeps capacity at 1 MJ floor")

-- Push n2 pressure past 1,200 kPa and confirm relief valve vents non-helium into room.
local room_n2_before_relief = sum_room_gas(1, 1, 14, 8, "n2")
assert(t.foul_vessel(5, 5, "n2", "gas", 600.0, 293.15), "overpressurize n2 vessel above relief")
local vessel_n2_before_relief = vessel_gas_moles(must_vessel(5, 5), "n2")
t.run_seconds(12)
local vessel_n2_after_relief = vessel_gas_moles(must_vessel(5, 5), "n2")
local room_n2_after_relief = sum_room_gas(1, 1, 14, 8, "n2")
assert(
    vessel_n2_after_relief < vessel_n2_before_relief - 50.0,
    "relief valve vents overpressurized n2: "
        .. tostring(vessel_n2_before_relief)
        .. " -> "
        .. tostring(vessel_n2_after_relief)
)
assert(
    room_n2_after_relief > room_n2_before_relief + 30.0,
    "relief-vented n2 enters the bay: "
        .. tostring(room_n2_before_relief)
        .. " -> "
        .. tostring(room_n2_after_relief)
)

-- Unbolt coolant pipes on the piped n2 unit and confirm all n2 vents out into the bay.
local unbolt_n2_before = vessel_gas_moles(must_vessel(11, 5), "n2")
assert(unbolt_n2_before > 80.0, "piped unit holds n2 before unbolt: " .. tostring(unbolt_n2_before))
local room_n2_before_unbolt = sum_room_gas(1, 1, 14, 8, "n2")
-- Relief venting can nudge the engineer off (9, 5); reposition cleanly in reach.
t.staff_edit({ Move = { target = t.body_id(p7), pos = { x = 9, y = 5, z = 0 } } })
t.give(p7, "wrench")
t.tick()
t.click(p7, 10, 5, must_target(p7, 10, 5, "grav_smes"))
t.run_seconds(7)
assert(must_structure(11, 5).state == "wired", "wrench unbolts pipes from piped to wired")
local unbolt_n2_after = vessel_gas_moles(must_vessel(11, 5), "n2")
local room_n2_after_unbolt = sum_room_gas(1, 1, 14, 8, "n2")
assert(unbolt_n2_after < 1.0, "unbolting pipes vents all non-helium gas: " .. tostring(unbolt_n2_after))
assert(
    room_n2_after_unbolt > room_n2_before_unbolt + 60.0,
    "unbolted n2 releases into bay: "
        .. tostring(room_n2_before_unbolt)
        .. " -> "
        .. tostring(room_n2_after_unbolt)
)

assert(#t.script_errors() == 0, "no script errors across gravity battery helium tests")
