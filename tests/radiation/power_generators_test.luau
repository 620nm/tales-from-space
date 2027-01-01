-- Radiation power generators & gamma radiolysis spec (P136.24):
--   1. `radiation_collector`:
--        * Outputs 0 W when off (empty or docked) and when active with an empty
--          cradle or non-plasma vessel (`lab_flask` with `o2`).
--        * Accepts both `gas_tank` (`emergency_tank`) and `vessel` (`lab_flask`)
--          in its dock, toggles `off` / `active` on bare-hand click, and ejects
--          the docked vessel on `alt_primary`.
--        * Under 1 g Ra-226 (10.34 mW gamma at 1 m in open air), 100 kW gamma,
--          and 1 MW gamma: `0 < output_w <= absorbed_j / dt_s` strictly at 25%
--          efficiency (~0.204 mW / ~1.974 kW / ~19.74 kW).
--        * Under bright gamma (1 MW), docked plasma undergoes `DoseDriven`
--          `plasma_radiolysis`: `plasma` visibly falls while `tritium` visibly
--          rises, conserving total gas moles (`1:1`) without instant exhaustion.
--   2. `rtg`:
--        * Starts active automatically from `entity.initialize.done` with
--          `0.1 mol` Po-210 (`3024.6 W` thermal -> `302.5 W` electrical at 10%
--          efficiency, strictly `<= P_th`).
--        * Reads exact `0 Sv/s` outside its `40 kg/m2` steel casing even in
--          vacuum (tile reading and adjacent standing body).
--        * Scales down smoothly to half output after one Po-210 half-life and
--          drops to `0 W` (`idle` state) once `polonium` decays completely into
--          `lead` + `helium`.

local LN2 = math.log(2.0)
local PO210_HALF_LIFE_S = 1.19556864e7
local PO210_THERMAL_W_PER_MOL = (LN2 / PO210_HALF_LIFE_S) * 5.216962e11
local RTG_INITIAL_MOL = 0.1
local RTG_INITIAL_THERMAL_W = RTG_INITIAL_MOL * PO210_THERMAL_W_PER_MOL
local RTG_INITIAL_ELECTRICAL_W = RTG_INITIAL_THERMAL_W * 0.10

local function bus_watts(x: number, y: number): number
    local structure = assert(t.structure_at(x, y), "generator structure present")
    return t.bus_supply(structure.entity) or 0.0
end

local function vessel_gas(item_id: number, substance: string): number
    local reading = assert(t.vessel(item_id), "vessel reading exists")
    local entry = reading.contents[substance]
    if entry == nil then
        return 0.0
    end
    return entry.gas or 0.0
end

local function vessel_solid(item_id: number, substance: string): number
    local reading = assert(t.vessel(item_id), "vessel reading exists")
    local entry = reading.contents[substance]
    if entry == nil then
        return 0.0
    end
    return entry.solid or 0.0
end

local function assert_rel(got: number, want: number, rel: number, label: string): ()
    local tol = math.abs(want) * rel
    if math.abs(got - want) > tol then
        error(
            label
                .. ": got "
                .. tostring(got)
                .. ", wanted "
                .. tostring(want)
                .. " (+/- "
                .. tostring(tol)
                .. ")"
        )
    end
end

-- ---------------------------------------------------------------------------
-- 1. RADIATION COLLECTOR: OFF/ACTIVE, GAS-TANK & VESSEL DOCKING, CONSERVATION
--    UNDER 1 g Ra-226 / 100 kW / 1 MW GAMMA, AND PLASMA RADIOLYSIS TO TRITIUM.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "radiation collector bench",
    needs: ["gravity"],
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "ra_1g_air": (
            rows: [
                ("o2", 26.1914),
                ("n2", 98.5295),
                ("radium", 0.004424778761061947),
            ],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            tagged_areas: [
                (key: "operator_shelter", name: (key: "lunatic/tfs:area.radiation_shelter.name"), spans: [(y: 3, x0: 3, x1: 3)], tags: ["radiation_shelter"]),
            ],
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            conduits: [
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (3, 3, "player_spawn"),
                (3, 2, "radiation_collector"),
            ],
            painted: [
                (2, 2, "ra_1g_air"),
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
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local operator = t.join()
t.run_ticks(2)

local COLLECTOR_X, COLLECTOR_Y = 3, 2
local collector_ent = assert(t.structure_at(COLLECTOR_X, COLLECTOR_Y), "radiation_collector spawned")
assert(collector_ent.state == "off", "radiation_collector starts off")

-- While off and empty beside 1 g Ra-226, bus output stays exact 0 W.
t.run_seconds(3.5)
assert(bus_watts(COLLECTOR_X, COLLECTOR_Y) == 0.0, "off empty collector outputs 0 W")

-- Dock a plasma-charged `emergency_tank` (`gas_tank` tag); while still off, output stays 0 W.
local plasma_tank = t.give(operator, "emergency_tank")
t.run_ticks(1)
assert(t.charge(plasma_tank, "plasma", 800.0), "charged emergency_tank with 800 kPa plasma")
t.click(
    operator,
    COLLECTOR_X,
    COLLECTOR_Y,
    (assert(t.target_at(operator, COLLECTOR_X, COLLECTOR_Y, "radiation_collector")))
)
t.run_ticks(2)
assert(t.hands(operator).held == nil, "plasma emergency_tank docked into radiation_collector")
assert(
    assert(t.structure_at(COLLECTOR_X, COLLECTOR_Y)).state == "off",
    "docking tank does not auto-switch collector on"
)
t.run_seconds(3.5)
assert(bus_watts(COLLECTOR_X, COLLECTOR_Y) == 0.0, "off collector with plasma tank outputs 0 W")

-- Bare-hand click switches collector active; under 1 g Ra-226 at 1 m in open
-- air, output is honest ~0.204 mW (`0 < output_w <= absorbed_j / dt_s`).
t.click(
    operator,
    COLLECTOR_X,
    COLLECTOR_Y,
    (assert(t.target_at(operator, COLLECTOR_X, COLLECTOR_Y, "radiation_collector")))
)
t.run_ticks(2)
assert(
    assert(t.structure_at(COLLECTOR_X, COLLECTOR_Y)).state == "active",
    "bare-hand click activates radiation_collector"
)
t.run_seconds(3.5)

local rad_1g = assert(t.radiation_read(collector_ent.entity), "collector radiation reading under 1 g Ra-226")
local absorbed_w_1g = (rad_1g.absorbed_j or 0.0) / 1.0
local out_1g = bus_watts(COLLECTOR_X, COLLECTOR_Y)
assert(
    absorbed_w_1g > 7.0e-4 and absorbed_w_1g < 9.5e-4,
    "1 g Ra-226 at 1 m delivers ~0.817 mW on 1 m2 collector, got " .. tostring(absorbed_w_1g)
)
assert(
    out_1g > 0.0 and out_1g <= absorbed_w_1g,
    "1 g Ra-226 collector output must satisfy 0 < output_w <= absorbed_w: out="
        .. tostring(out_1g)
        .. ", absorbed="
        .. tostring(absorbed_w_1g)
)
assert_rel(out_1g, absorbed_w_1g * 0.25, 0.02, "1 g Ra-226 collector runs at 25% efficiency")

-- Bright 100 kW gamma source at 1 m east: ~7.90 kW incident -> ~1.97 kW electrical.
assert(t.radiation_set_source({ x = 4, y = 2 }, { gamma = 100000.0 }) == nil)
t.run_seconds(3.5)

local rad_100k = assert(t.radiation_read(collector_ent.entity), "collector reading under 100 kW gamma")
local absorbed_w_100k = (rad_100k.absorbed_j or 0.0) / 1.0
local out_100k = bus_watts(COLLECTOR_X, COLLECTOR_Y)
assert(
    absorbed_w_100k > 7500.0 and absorbed_w_100k < 8200.0,
    "100 kW gamma at 1 m delivers ~7.90 kW on 1 m2 collector, got " .. tostring(absorbed_w_100k)
)
assert(
    out_100k > 0.0 and out_100k <= absorbed_w_100k,
    "100 kW gamma collector output must satisfy 0 < output_w <= absorbed_w"
)
assert_rel(out_100k, absorbed_w_100k * 0.25, 0.02, "100 kW gamma collector runs at 25% efficiency")

-- 1 MW gamma source at 1 m east across 5 s: ~19.74 kW electrical (10x scaling)
-- AND docked plasma undergoes DoseDriven `plasma_radiolysis` into `tritium`.
local plasma_before = vessel_gas(plasma_tank, "plasma")
local tritium_before = vessel_gas(plasma_tank, "tritium")
assert(plasma_before > 0.5, "docked tank holds substantial plasma before 1 MW irradiation")

assert(t.radiation_set_source({ x = 4, y = 2 }, { gamma = 1000000.0 }) == nil)
t.run_seconds(5.0)

local rad_1m = assert(t.radiation_read(collector_ent.entity), "collector reading under 1 MW gamma")
local absorbed_w_1m = (rad_1m.absorbed_j or 0.0) / 1.0
local out_1m = bus_watts(COLLECTOR_X, COLLECTOR_Y)
assert(
    absorbed_w_1m > 75000.0 and absorbed_w_1m < 82000.0,
    "1 MW gamma at 1 m delivers ~78.97 kW on 1 m2 collector, got " .. tostring(absorbed_w_1m)
)
assert(
    out_1m > 0.0 and out_1m <= absorbed_w_1m,
    "1 MW gamma collector output must satisfy 0 < output_w <= absorbed_w"
)
assert_rel(out_1m, absorbed_w_1m * 0.25, 0.02, "1 MW gamma collector runs at 25% efficiency")
assert_rel(out_1m / out_100k, 10.0, 0.05, "1 MW output scales 10x over 100 kW")

local plasma_after = vessel_gas(plasma_tank, "plasma")
local tritium_after = vessel_gas(plasma_tank, "tritium")
local plasma_spent = plasma_before - plasma_after
local tritium_made = tritium_after - tritium_before
assert(
    plasma_spent > 0.03 and plasma_after > plasma_before * 0.5,
    "5 s under 1 MW gamma visibly converts a fraction of plasma without total exhaustion: before="
        .. tostring(plasma_before)
        .. ", after="
        .. tostring(plasma_after)
)
assert(
    tritium_made > 0.03,
    "plasma_radiolysis produces visible tritium inside docked tank, got " .. tostring(tritium_made)
)
assert(
    math.abs(plasma_spent - tritium_made) < 1e-5,
    "plasma_radiolysis conserves 1:1 gas moles: spent="
        .. tostring(plasma_spent)
        .. ", made="
        .. tostring(tritium_made)
)

-- Eject plasma tank via `alt_primary`: active collector with empty dock drops to 0 W.
t.use_item(
    operator,
    (assert(t.target_at(operator, COLLECTOR_X, COLLECTOR_Y, "radiation_collector"))),
    "alt_primary"
)
t.run_ticks(2)
assert(t.hands(operator).held == "emergency_tank", "alt_primary ejects docked tank into free hand")
t.run_seconds(3.5)
assert(bus_watts(COLLECTOR_X, COLLECTOR_Y) == 0.0, "active collector with empty dock outputs 0 W")

-- Dock a non-plasma `lab_flask` (`vessel` tag) filled with water: still 0 W under 1 MW gamma.
t.drop(operator)
t.run_ticks(1)
local water_flask = t.give(operator, "lab_flask")
t.run_ticks(1)
assert(t.charge(water_flask, "water", 1.0, { phase = "liquid" }), "charged lab_flask with water")
t.click(
    operator,
    COLLECTOR_X,
    COLLECTOR_Y,
    (assert(t.target_at(operator, COLLECTOR_X, COLLECTOR_Y, "radiation_collector")))
)
t.run_ticks(2)
assert(t.hands(operator).held == nil, "water lab_flask docked into radiation_collector")
t.run_seconds(3.5)
assert(
    bus_watts(COLLECTOR_X, COLLECTOR_Y) == 0.0,
    "active collector with non-plasma vessel outputs 0 W even under 1 MW gamma"
)

-- Bare-hand click switches collector back off cleanly.
t.click(
    operator,
    COLLECTOR_X,
    COLLECTOR_Y,
    (assert(t.target_at(operator, COLLECTOR_X, COLLECTOR_Y, "radiation_collector")))
)
t.run_ticks(2)
assert(
    assert(t.structure_at(COLLECTOR_X, COLLECTOR_Y)).state == "off",
    "bare-hand click turns radiation_collector off"
)
assert(#t.script_errors() == 0, "radiation_collector bench finishes with zero script errors")

-- ---------------------------------------------------------------------------
-- 2. RTG: 0.1 mol Po-210 -> ~302.5 W ELECTRICAL (<= 3024.6 W THERMAL),
--    0 Sv/s OUTSIDE STEEL CASING IN VACUUM, AND SMOOTH DECAY TO 0 W / IDLE.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "rtg vacuum bench",
    needs: ["gravity"],
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "vac": (rows: [], temperature_k: 293.15, amount: total),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#####",
            ],
            conduits: [
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (3, 1, "player_spawn"),
                (2, 1, "rtg"),
            ],
            painted: [
                (1, 1, "vac"), (2, 1, "vac"), (3, 1, "vac"),
                (1, 2, "vac"), (2, 2, "vac"), (3, 2, "vac"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local observer = t.join()
t.run_seconds(3.5)

local RTG_X, RTG_Y = 2, 1
local rtg_ent = assert(t.structure_at(RTG_X, RTG_Y), "rtg spawned")
assert(rtg_ent.state == "active", "rtg activates automatically on spawn without manual poking")

local rtg_w0 = bus_watts(RTG_X, RTG_Y)
assert(
    rtg_w0 > 0.0 and rtg_w0 <= RTG_INITIAL_THERMAL_W,
    "rtg output must satisfy 0 < output_w <= thermal decay power: got " .. tostring(rtg_w0)
)
assert_rel(
    rtg_w0,
    RTG_INITIAL_ELECTRICAL_W,
    0.01,
    "rtg with 0.1 mol Po-210 delivers ~302.5 W electrical (10% of 3024.6 W thermal)"
)

-- Steel casing (40 kg/m2) stops 100% of Po-210 alpha even in vacuum: exact 0 Sv/s outside.
local adj_read = assert(t.radiation_read({ x = 3, y = 1 }), "adjacent tile reading outside rtg")
assert(
    adj_read.rate_sv_s == 0.0 and adj_read.rate_gy_s == 0.0,
    "rtg reads exact 0 Sv/s outside steel casing in vacuum, got " .. tostring(adj_read.rate_sv_s)
)
local body_dose = assert(t.radiation_body_dose(observer), "adjacent body dose readout")
assert(
    body_dose.rate_sv_s == 0.0 and body_dose.burden_sv == 0.0,
    "crew standing beside rtg in vacuum take exact 0 Sv"
)

-- Step one exact Po-210 half-life: output drops smoothly to half (~151.2 W) while active.
t.radiation_step_pass(PO210_HALF_LIFE_S)
t.run_seconds(3.5)

local rtg_w_half = bus_watts(RTG_X, RTG_Y)
assert(
    rtg_w_half > 0.0 and rtg_w_half <= 0.5 * RTG_INITIAL_THERMAL_W,
    "half-depleted rtg output stays strictly bounded by remaining thermal power"
)
assert_rel(
    rtg_w_half,
    0.5 * RTG_INITIAL_ELECTRICAL_W,
    0.01,
    "after 1 Po-210 half-life, rtg output drops smoothly to half (~151.2 W)"
)
assert(assert(t.structure_at(RTG_X, RTG_Y)).state == "active", "half-depleted rtg remains active")

-- Decay remaining Po-210 completely (~42 half-lives): output drops to 0 W and state turns idle.
t.radiation_step_pass(5.0e8)
t.run_seconds(3.5)

assert(
    bus_watts(RTG_X, RTG_Y) == 0.0,
    "depleted rtg drops smoothly to 0 W, got " .. tostring(bus_watts(RTG_X, RTG_Y))
)
assert(
    assert(t.structure_at(RTG_X, RTG_Y)).state == "idle",
    "depleted rtg switches to idle state"
)
assert(
    vessel_solid(rtg_ent.entity, "polonium") == 0.0,
    "depleted rtg has zero remaining polonium"
)
assert_rel(
    vessel_solid(rtg_ent.entity, "lead"),
    RTG_INITIAL_MOL,
    0.01,
    "depleted rtg conserves 0.1 mol polonium into 0.1 mol stable lead"
)
assert_rel(
    vessel_gas(rtg_ent.entity, "helium"),
    RTG_INITIAL_MOL,
    0.01,
    "depleted rtg conserves 0.1 mol alpha decays into 0.1 mol helium"
)
assert(#t.script_errors() == 0, "rtg bench finishes with zero script errors")
