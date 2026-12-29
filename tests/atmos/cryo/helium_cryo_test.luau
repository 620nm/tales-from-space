local conduit_matter = require("@helpers/conduit_matter")
local power_window = require("@helpers/power_window")
local ui_controls = require("@helpers/ui_controls")

-- Cryogenic helium storage, boil-off relief, and closed-cycle liquefaction:
--   1. A vacuum-jacketed liquid dewar filled with the liquid-helium charge
--      (900 L at 3.0 K) holds liquid helium for 10 game minutes without
--      significant thermal or phase drift.
--   2. Warming that dewar past helium's critical temperature boils the
--      liquid into vapor and opens its 1,200 kPa relief valve to vent
--      boil-off gas into the room without rupturing the vessel or dumping
--      liquid.
--   3. A powered helium cryocooler pulls pressurized helium gas in a pipe
--      run below 4.22 K until liquid helium condenses; cutting room power
--      at the APN halts cooling immediately and restoring power resumes it.

local HE_BOIL_K = 4.22
local HE_FLOOR_K = 2.7
local ROOM_K = 293.15
local DEWAR_RELIEF_KPA = 1200.0

local function near(got: number, want: number, slack: number, what: string): ()
    assert(math.abs(got - want) <= slack, what .. ": got " .. tostring(got) .. ", want " .. tostring(want))
end

local function must_number(value: number?, what: string): number
    if value == nil then
        error(what .. ": missing reading")
    end
    return value
end

local function must_vessel(x: number, y: number, selector: string): SpecMatterVessel
    local vessel = t.vessel_at(x, y, selector)
    if vessel == nil then
        error("expected " .. selector .. " at (" .. tostring(x) .. ", " .. tostring(y) .. ")")
    end
    return vessel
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

local function dewar_helium(x: number, y: number): (SpecMatterVessel, number, number)
    local vessel = must_vessel(x, y, "dewar")
    local he = vessel.contents.helium
    local liquid = if he ~= nil then (he.liquid or 0.0) else 0.0
    local gas = if he ~= nil then (he.gas or 0.0) else 0.0
    return vessel, liquid, gas
end

local function room_helium_gas(x: number, y: number): number
    local gas = t.room_gas(x, y)
    return if gas ~= nil then (gas.helium or 0.0) else 0.0
end

local function room_helium_liquid(x: number, y: number): number
    local liquid = t.room_liquid(x, y)
    return if liquid ~= nil then (liquid.helium or 0.0) else 0.0
end

local function pipe_helium_liquid(x: number, y: number): number
    local liquid = conduit_matter.liquid(x, y)
    return if liquid ~= nil then (liquid.helium or 0.0) else 0.0
end

-- ---------------------------------------------------------------------------
-- Tests 1 & 2: filled liquid-helium dewar holds steady for 10 game minutes,
-- then warming boils the liquid and its relief valve vents boil-off vapor.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "liquid helium dewar bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        // Matches content/blends/liquid_helium.luau: 900 L liquid He at 3.0 K
        // (0.125 g/mL, 4.0026 g/mol -> 28,106.73 mol in a 1,000 L dewar).
        "liquid_helium": (rows: [
            ("helium", 28106.7306),
        ], temperature_k: 3.0, amount: total),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [
                (2, 2, "player_spawn"),
                (1, 1, "dewar", { "blend": "liquid_helium" }),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    0
)

-- Join so the round leaves `Preparing` and metabolism settles the dewar's
-- saturated headspace vapor (~38 kPa at ~2.97 K) over the 900 L liquid slug.
local _p = t.join()
t.tick()
t.run_seconds(2)

local dewar_0, liq_0, gas_0 = dewar_helium(1, 1)
assert(dewar_0.volume_l == 1000.0, "dewar shell is 1,000 L")
assert(dewar_0.temp_k > HE_FLOOR_K and dewar_0.temp_k < HE_BOIL_K, "dewar settles cold: " .. tostring(dewar_0.temp_k))
assert(dewar_0.pressure_kpa < 100.0, "saturated 3 K headspace stays well below 1 atm: " .. tostring(dewar_0.pressure_kpa))
assert(liq_0 > 27000.0, "liquid helium slug fills the dewar: " .. tostring(liq_0))
assert(gas_0 > 50.0, "saturated vapor occupies the 100 L ullage headspace: " .. tostring(gas_0))
assert(must_structure(1, 1).sprite == "dewar", "90% filled loose dewar wears the full sprite")

-- Test 1: hold for 10 game minutes without significant thermal or phase drift.
t.run_seconds(600)

local dewar_10m, liq_10m, _ = dewar_helium(1, 1)
near(dewar_10m.temp_k, dewar_0.temp_k, 0.05, "liquid helium temperature holds for 10 game minutes")
near(liq_10m, liq_0, 5.0, "liquid helium mass holds for 10 game minutes")
near(dewar_10m.pressure_kpa, dewar_0.pressure_kpa, 1.0, "headspace pressure holds for 10 game minutes")
assert(room_helium_gas(1, 1) < 1e-6, "no helium escaped a cold intact dewar")

-- Test 2: warm the dewar so liquid helium boils and drives headspace pressure
-- above the 1,200 kPa relief threshold (below 2,500 kPa rating / 3,000 kPa
-- rupture limit). 100 mol of 3,000 K helium adds ~3.75 MJ, boiling the
-- ~27,950 mol liquid charge to ~6.45 K gas at ~1,514 kPa before relief.
assert(t.foul_vessel(1, 1, "helium", "gas", 100.0, 3000.0), "thermal load applied to dewar")
t.run_seconds(25)

local dewar_warm, liq_warm, _ = dewar_helium(1, 1)
assert(liq_warm < liq_10m - 10000.0, "warming boiled liquid helium inside the dewar: " .. tostring(liq_warm))
assert(dewar_warm.temp_k > HE_BOIL_K, "warmed dewar crossed above helium's boiling point: " .. tostring(dewar_warm.temp_k))
assert(
    dewar_warm.pressure_kpa <= DEWAR_RELIEF_KPA + 50.0,
    "relief valve bled headspace pressure down to its setpoint: " .. tostring(dewar_warm.pressure_kpa)
)

local total_room_he_gas = 0.0
local total_room_he_liq = 0.0
for y = 1, 3 do
    for x = 1, 3 do
        total_room_he_gas = total_room_he_gas + room_helium_gas(x, y)
        total_room_he_liq = total_room_he_liq + room_helium_liquid(x, y)
    end
end
assert(
    total_room_he_gas > 4000.0,
    "relief valve vented thousands of moles of boil-off helium vapor: " .. tostring(total_room_he_gas)
)
assert(total_room_he_liq < 1e-3, "relief valve vented vapor only, never dumping liquid: " .. tostring(total_room_he_liq))
assert(#t.ledger_rows("pressure_damaged") == 0, "relief venting kept the dewar undamaged")
assert(must_structure(1, 1).state == "displaced", "intact dewar did not rupture")

-- ---------------------------------------------------------------------------
-- Test 3: powered helium cryocooler chills pressurized helium gas in a pipe
-- below 4.22 K to condense liquid helium; cutting power halts cooling.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "helium cryocooler bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    blends: {
        // Two 70 L pipe lengths at 5,000 mol/m3 charge 700 mol He into the
        // 340 L run (~5,018 kPa at 293.15 K), exceeding Psat(2.7 K) = 26.8 kPa
        // once chilled so ~295 mol condense into liquid helium.
        "pressurized_helium": (rows: [
            ("helium", 5000.0),
        ], temperature_k: 293.15, amount: per_m3),
    },
    levels: [(
        rows: [
            "########",
            "#......#",
            "#.....g#",
            "########",
        ],
        conduits: [
            // Backbone (l2) from generator (6, 2) to APN (1, 2) only.
            (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            // Gated room branch (l1) from APN (1, 2) to cryocooler (3, 1).
            (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            // Pressurized helium L3 pipe run plumbed into the cryocooler mouth.
            (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("pressurized_helium")),
            (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("pressurized_helium")),
        ],
        structures: [
            (2, 2, "player_spawn"),
            (1, 2, "apn"),
            (3, 1, "helium_cryocooler"),
        ],
    )],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],
)]==],
    7
)

local p = t.join()
t.tick()
t.run_seconds(3)

local cooler_0 = must_structure(3, 1)
assert(cooler_0.id == "helium_cryocooler", "helium cryocooler stands on the pipe run")
assert(cooler_0.state == "idle", "cryocooler starts idle")
assert(cooler_0.sprite == "helium_cryocooler_idle", "idle cryocooler wears helium_cryocooler_idle")
near(must_number(conduit_matter.temperature(1, 1), "initial helium pipe temp"), ROOM_K, 1.0, "pipe opens at room temperature")
assert(pipe_helium_liquid(1, 1) == 0.0, "room-temperature helium starts purely gaseous")

-- Open the cryocooler panel, verify its 2.7..293.15 K range and 2.7 K default,
-- and switch it on.
t.click(p, 3, 1, must_target(p, 3, 1, "helium_cryocooler"))
t.tick()
local panel = ui_controls.record(t.ui(p))
local live = ui_controls.live(panel)
local setpoint = ui_controls.record(live.target_k)
near(ui_controls.number(setpoint.value), HE_FLOOR_K, 0.01, "cryocooler defaults to 2.7 K")
near(ui_controls.number(setpoint.min), HE_FLOOR_K, 0.01, "cryocooler floor is 2.7 K")
near(ui_controls.number(setpoint.max), ROOM_K, 0.01, "cryocooler ceiling is 293.15 K")
assert(ui_controls.record(live.powered).value == true, "cryocooler is powered off the APN")

ui_controls.toggle(p, "on")
t.run_ticks(2)
local cooler_on = must_structure(3, 1)
assert(cooler_on.state == "running", "cryocooler runs once switched on")
assert(cooler_on.sprite == "helium_cryocooler_running", "running cryocooler wears helium_cryocooler_running")

-- Let it pull the helium run partway down, then cut room power at the APN.
t.run_seconds(1)
local partial_k = must_number(conduit_matter.temperature(1, 1), "partially cooled helium pipe temp")
assert(partial_k < 250.0, "powered cryocooler cools the helium pipe: " .. tostring(partial_k))

t.ui_close(p)
t.tick()
t.click(p, 1, 2, must_target(p, 1, 2, "apn"))
t.tick()
power_window.toggle(p, "gates_master")
t.run_seconds(3)

assert(must_structure(3, 1).state == "idle", "cryocooler stops running when room power is cut")
local cut_k = must_number(conduit_matter.temperature(1, 1), "pipe temp after power cut")
assert(cut_k > 15.0 and cut_k < 250.0, "power cut caught the pipe mid-cooldown: " .. tostring(cut_k))

t.run_seconds(20)
local held_k = must_number(conduit_matter.temperature(1, 1), "pipe temp while unpowered")
near(held_k, cut_k, 0.5, "cutting power halts cryocooler cooling")

-- Restore power and let the cryocooler chill helium gas below 4.22 K to liquid.
power_window.toggle(p, "gates_master")
t.run_seconds(3)
assert(must_structure(3, 1).state == "running", "cryocooler resumes running once power returns")

t.run_seconds(40)
local cold_k = must_number(conduit_matter.temperature(1, 1), "chilled helium pipe temp")
assert(cold_k < HE_BOIL_K, "powered cryocooler cooled helium pipe below 4.22 K: " .. tostring(cold_k))
-- `conduit_matter.liquid` reports liters (~295 mol * 0.03202 L/mol ≈ 9.4 L at 2.7 K).
local condensed_he_l = pipe_helium_liquid(1, 1)
assert(condensed_he_l > 5.0, "chilled helium gas condensed into liquid helium (L): " .. tostring(condensed_he_l))
