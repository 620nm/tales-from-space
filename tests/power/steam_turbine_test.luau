local ui_controls = require("@helpers/ui_controls")

-- Rankine steam turbine physics, zero-cheat invariants, and
-- turbine_computer control:
--   Row 1: hot steam (550 K) -> vacuum condenser (linked via turbine_computer)
--   Row 3: cold high-pressure N2 (293 K, ~6 MPa) -> 0 W (no N2 pump cheat)
--   Row 5: hot dry N2 (1500 K, no water) -> 0 W (steam-only Rankine cycle)
--   Row 7: hot steam -> hotter exhaust (700 K) -> 0 W (Second Law sink gate)
--   Row 9: hot steam -> N2 back-pressure condenser -> less power than vacuum
--   Row 13: hot steam -> wall-blocked exhaust -> 0 W (no blocked-exhaust exploit)

local CHANNEL = "turbine"

t.world(
    [==[(
    name: "steam turbine test hall",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'R': (composition: (components: [(component: "station_base"), (component: "reinforced_wall")])),
        'r': (composition: (components: [(component: "station_base"), (component: "reinforcement")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "RRRRRRRRRRR",
                "Rr...rR...#",
                "RRRRRRR...#",
                "Rr...rR.G.#",
                "RRRRRRR..o#",
                "Rr...rR...#",
                "RRRRRRR...#",
                "Rr...rR...#",
                "RRRRRRR...#",
                "Rr...rR...#",
                "RRRRRRR...#",
                "RRRRRRR...#",
                "RRRRRRRRRRR",
                "Rr...RR...#",
                "RRRRRRRRRRR",
            ],
            conduits: [
                (x: 8, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 5, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 7, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 9, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 13, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (8, 5, "player_spawn"),
                (7, 4, "apn", { "device_link_1": "network_card" }),
                (2, 1, "steam_inlet", "closed", { "dir": "east" }),
                (3, 1, "steam_core", "closed", { "dir": "east" }),
                (4, 1, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 3, "steam_inlet", "closed", { "dir": "east" }),
                (3, 3, "steam_core", "closed", { "dir": "east", "running": true }),
                (4, 3, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 5, "steam_inlet", "closed", { "dir": "east" }),
                (3, 5, "steam_core", "closed", { "dir": "east", "running": true }),
                (4, 5, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 7, "steam_inlet", "closed", { "dir": "east" }),
                (3, 7, "steam_core", "closed", { "dir": "east", "running": true }),
                (4, 7, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 9, "steam_inlet", "closed", { "dir": "east" }),
                (3, 9, "steam_core", "closed", { "dir": "east", "running": true }),
                (4, 9, "steam_exhaust", "closed", { "dir": "east" }),
                (2, 13, "steam_inlet", "closed", { "dir": "east" }),
                (3, 13, "steam_core", "closed", { "dir": "east", "running": true }),
                (4, 13, "steam_exhaust", "closed", { "dir": "east" }),
            ],
            machines: [(8, 6, "turbine_computer")],
            links: [(7, 4, 3, 1), (7, 4, 8, 6)],
            painted: [
                (1, 1, "hot_steam"),
                (1, 3, "cold_n2"),
                (1, 5, "hot_n2"),
                (1, 7, "hot_steam"),
                (5, 7, "hot_exhaust"),
                (1, 9, "hot_steam"),
                (5, 9, "air_backpressure"),
                (1, 13, "hot_steam"),
                (7, 5, "room_air"), (8, 5, "room_air"), (9, 5, "room_air"),
                (7, 6, "room_air"), (8, 6, "room_air"), (9, 6, "room_air"),
            ],
        ),
    ],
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
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
    ],
    blends: {
        "hot_steam": (rows: [("water", 180.0)], temperature_k: 550.0, amount: per_m3),
        "cold_n2": (rows: [("n2", 1000.0)], temperature_k: 293.15, amount: per_m3),
        "hot_n2": (rows: [("n2", 180.0)], temperature_k: 1500.0, amount: per_m3),
        "hot_exhaust": (rows: [("n2", 5.0)], temperature_k: 700.0, amount: per_m3),
        "air_backpressure": (rows: [("n2", 260.0)], temperature_k: 300.0, amount: per_m3),
        "room_air": (rows: [("n2", 32.9), ("o2", 8.7)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    0
)

local p = t.join()
t.tick()

local function bus_watts(x: number, y: number): number
    local core = assert(t.structure_at(x, y), "steam_core present")
    return t.bus_supply(core.entity) or 0
end

local function script_data(): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(p, CHANNEL), "turbine console open"))
    return ui_controls.record(panel.data)
end

local function control(suffix: string): string
    local address = assert(t.ui_document(p, CHANNEL), "window address")
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

local function eventually(holds: () -> boolean, seconds: number): boolean
    local waited = 0
    while not holds() do
        if waited >= seconds then
            return false
        end
        t.run_seconds(0.2)
        waited += 0.2
    end
    return true
end

-- Turbine computer auto-links Row 1 steam_core at round start without manual selection.
local console_target = assert(t.target_at(p, 8, 6, "turbine_computer"))
assert(
    eventually(function()
        local target = t.field(console_target, "lunatic/tfs:turbine_target")
        return type(target) == "string" and target ~= ""
    end, 2),
    "console auto-links steam_core at round start before opening"
)
t.click(p, 8, 6, console_target)
t.run_ticks(2)
assert(script_data().linked == true, "console opens already linked to steam_core")
local candidates = ui_controls.rows(script_data().candidates)
assert(#candidates == 1, "console discovers steam_core on hub")
assert(candidates[1].selected == true, "steam_core candidate is auto-selected")
assert(
    eventually(function()
        return script_data().connected == true
    end, 5),
    "console connects to auto-linked steam_core without manual selection"
)
t.ui_press(p, control("/toggle_power"))
assert(
    eventually(function()
        return script_data().active == true
    end, 5),
    "console starts steam_core"
)

-- Advance until Row 1 delivers watts to the power grid and console refreshes.
assert(
    eventually(function()
        return bus_watts(3, 1) > 5000 and ui_controls.number(script_data().power_w) > 5000
    end, 8),
    "hot steam into vacuum condenser must generate >5 kW on bus and console"
)

local p1_half = bus_watts(3, 1)
local p2_cold = bus_watts(3, 3)
local p3_hot_n2 = bus_watts(3, 5)
local p4_hot_sink = bus_watts(3, 7)
local p5_back = bus_watts(3, 9)
local p6_walled = bus_watts(3, 13)

assert(ui_controls.number(script_data().rpm) > 100, "steam_core spins under load")

-- First Law check: exhaust steam cooled below intake temperature.
local intake_t = t.room_temperature(1, 1) or 0
local exhaust_t = t.room_temperature(5, 1) or 0
assert(
    exhaust_t > 0 and exhaust_t < intake_t,
    string.format("First Law: exhaust %.1f K must be cooler than intake %.1f K", exhaust_t, intake_t)
)

-- Zero-cheat invariants: cold N2, hot dry N2, and hotter exhaust produce 0 W.
assert(p2_cold == 0, string.format("cold pressurized N2 must generate 0 W, got %.1f W", p2_cold))
assert(p3_hot_n2 == 0, string.format("hot dry N2 must generate 0 W, got %.1f W", p3_hot_n2))
assert(p4_hot_sink == 0, string.format("hotter exhaust sink must generate 0 W, got %.1f W", p4_hot_sink))
assert(p6_walled == 0, string.format("wall-blocked exhaust must generate 0 W, got %.1f W", p6_walled))

-- Condenser back-pressure reduces expansion efficiency and power output.
assert(
    p5_back < p1_half,
    string.format("N2 back-pressure (%.1f W) must reduce output vs vacuum (%.1f W)", p5_back, p1_half)
)

-- Governor throttle check: raising intake from 0.5 to 1.0 applies via console.
local valve = control("/regulate")
t.ui_edit(p, valve, "1.0")
t.ui_press(p, valve, "change")
assert(
    eventually(function()
        return math.abs(ui_controls.number(script_data().intake) - 1.0) < 1e-6
    end, 5),
    "console raises steam_core intake to 1.0"
)
t.run_seconds(2.5)
local p1_full = bus_watts(3, 1)
assert(
    p1_full > 0,
    string.format("steam_core continues producing power at full throttle, got %.1f W", p1_full)
)

-- Overheat failure: a running turbine exposed to gas far past its rating
-- wears to zero integrity and detonates through `sim.force.radial`,
-- breaking the adjacent plain wall into a girder.
t.world(
    [==[(
    name: "steam turbine failure blast",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'R': (composition: (components: [(component: "station_base"), (component: "reinforced_wall")])),
        'r': (composition: (components: [(component: "station_base"), (component: "reinforcement")])),
    },
    levels: [
        (
            rows: [
                "RRRRRRR",
                "Rr...RR",
                "RR###RR",
                "R.....R",
                "R.....R",
                "RRRRRRR",
            ],
            conduits: [
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (5, 3, "player_spawn"),
                (2, 1, "steam_inlet", "closed", { "dir": "east" }),
                (3, 1, "steam_core", "closed", { "dir": "east", "running": true }),
                (4, 1, "steam_exhaust", "closed", { "dir": "east" }),
            ],
            painted: [
                (1, 1, "superhot_n2"),
                (1, 3, "room_air"), (2, 3, "room_air"), (3, 3, "room_air"), (4, 3, "room_air"), (5, 3, "room_air"),
                (1, 4, "room_air"), (2, 4, "room_air"), (3, 4, "room_air"), (4, 4, "room_air"), (5, 4, "room_air"),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
    blends: {
        "superhot_n2": (rows: [("n2", 10000000.0)], temperature_k: 1500000.0, amount: per_m3),
        "room_air": (rows: [("n2", 32.9), ("o2", 8.7)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    0
)
t.set_round_flag("lunatic/tfs:breathing", false)
local _observer = t.join()
t.tick()

local failed: SpecBlastResult? = nil
for _ = 1, 380 do
    t.run_seconds(2)
    local res = t.blast_result()
    if res ~= nil then
        failed = res
        break
    end
end
local summary = assert(failed, "overheated steam turbine fails and fires an engine blast wave")
assert(summary.reason == "steam_turbine", "blast summary attributes steam_turbine")
assert(summary.tiles_reached > 0 and summary.break_count > 0, "turbine blast breaks surrounding hull")
local broken_wall = assert(
    t.structure_at(3, 2),
    "adjacent plain wall leaves a girder under the turbine blast"
)
assert(
    broken_wall.id == "girder",
    "adjacent plain wall breaks down into a girder under the turbine blast"
)
