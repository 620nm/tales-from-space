-- Uranium construction/materials, 1D slab stack self-shielding, radioactive
-- waste barrel rupture & conserved contamination spread, and staff
-- `lunatic/tfs:radiation_leak_event` + wrench/welder repair spec (P136.23):
--   1. `uranium_wall` emits onto adjacent tiles AND shields a 1000 W gamma
--      source behind it to <2% (plus `girder` -> `uranium_wall` -> welder
--      disassembly conservation).
--   2. `uranium_sheet` stack self-shields sub-linearly (`rate(50) > rate(1)`
--      and `rate(50) < 3 * rate(1)`, matching exact 1D slab saturation);
--      `uranium_ore` emits measurable gamma.
--   3. `uranium_floor` (vertical attenuation + emit), `uranium_door` (closed
--      shields + emits; open drops shielding to zero), `uranium_window`, and
--      `window_uranium` all both emit and shield.
--   4. Breaking `waste_barrel` (crowbar AND melee toolbox strike) spills a
--      radioactive puddle + solid radium dust, coats the broken drum in a
--      conserved exterior film, spreads contamination via puddle step, dust
--      pickup, and clean-worker touch transfer, and conserves total world
--      radium-chain and tritiated-water-equivalent moles.
--   5. `lunatic/tfs:radiation_leak_event` marks a machine leaking and emits
--      gamma + beta with a Charter Command notice; unlit welder refuses while
--      wrench and lit welder seal the leak cleanly without shadowing normal
--      interactions on non-leaking structures.

local function require_read(target: SpecRadiationTarget, label: string): SpecRadiationRead
    local reading = t.radiation_read(target)
    if reading == nil then
        error(label .. ": expected radiation reading, got nil")
    end
    return reading
end

local function kind_gy_s(reading: SpecRadiationRead, kind: string): number
    local entry = reading.by_kind[kind]
    return if entry ~= nil then entry.rate_gy_s else 0.0
end

local function has_message(messages: { string }, needle: string): boolean
    local lowered = string.lower(needle)
    for i = 1, #messages do
        if string.find(string.lower(messages[i]), lowered, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function assert_no_raw_dose_units(messages: { string }): ()
    for i = 1, #messages do
        local line = messages[i]
        assert(
            string.find(line, "%f[%a][mMuU]?[Ss]v%f[%A]") == nil,
            "crew notice must never expose raw Sv units: " .. line
        )
        assert(
            string.find(line, "%f[%a][mMuU]?[Gg]y%f[%A]") == nil,
            "crew notice must never expose raw Gy units: " .. line
        )
    end
end

local function radium_chain_total(): number
    local sub = t.matter_totals().substances
    return (sub.radium or 0.0)
        + (sub.radon or 0.0)
        + (sub.polonium or 0.0)
        + (sub.lead or 0.0)
end

local function t2o_equiv_total(): number
    local sub = t.matter_totals().substances
    return (sub.tritiated_water or 0.0) + 0.5 * (sub.helium or 0.0)
end

local function room_radium(x: number, y: number): number
    local solid = t.room_solid(x, y)
    return if solid ~= nil then (solid.radium or 0.0) else 0.0
end

local function room_t2o(x: number, y: number): number
    local liquid = t.room_liquid(x, y)
    return if liquid ~= nil then (liquid.tritiated_water or 0.0) else 0.0
end

local function room_t2o_total(x: number, y: number): number
    local liquid = t.room_liquid(x, y)
    local gas = t.room_gas(x, y)
    local liq = if liquid ~= nil then (liquid.tritiated_water or 0.0) else 0.0
    local vap = if gas ~= nil then (gas.tritiated_water or 0.0) else 0.0
    return liq + vap
end

local function step_dir(
    player: number,
    dir: "north" | "south" | "east" | "west",
    want_x: number,
    want_y: number
): ()
    t.move(player, dir)
    t.run_seconds(0.5)
    local x, y = t.pos(player)
    assert(
        x == want_x and y == want_y,
        "expected player at (" .. want_x .. ", " .. want_y .. "), got (" .. x .. ", " .. y .. ")"
    )
end

local function assign_by_pos(players: { number }, want_x: number, want_y: number): number
    for i = 1, #players do
        local px, py = t.pos(players[i])
        if px == want_x and py == want_y then
            return players[i]
        end
    end
    error("no player spawned at (" .. want_x .. ", " .. want_y .. ")")
end

local function build_corridor_map(extra_structures: string): string
    local structures = if extra_structures ~= ""
        then "(1, 3, \"player_spawn\"), " .. extra_structures
        else "(1, 3, \"player_spawn\")"
    return [==[(
    name: "uranium corridor bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "rock")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#######",
                "#.....#",
                "#######",
            ],
            structures: []==] .. structures .. [==[],
            painted: [
                (1, 1, "vac"),
                (2, 1, "vac"),
                (3, 1, "vac"),
                (4, 1, "vac"),
                (5, 1, "vac"),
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
    blends: {
        "vac": (rows: [], temperature_k: 4.0, amount: total),
    },
)]==]
end

local function measure_corridor(extra_structures: string): (number, number)
    t.world(build_corridor_map(extra_structures), 0)
    t.join()
    t.tick()
    t.radiation_step_pass(1.0)
    -- Self-emission onto the adjacent tile (4, 1) before adding any external source.
    local self_gamma = kind_gy_s(require_read({ x = 4, y = 1 }, "corridor self emit"), "gamma")
    -- Bright 1000 W gamma source behind tile (3, 1) to measure barrier transmission at (5, 1).
    local refusal = t.radiation_set_source({ x = 1, y = 1 }, { gamma = 1000.0 })
    assert(refusal == nil, "setting 1000 W gamma source failed: " .. tostring(refusal))
    t.radiation_step_pass(1.0)
    local transmitted_gamma = kind_gy_s(require_read({ x = 5, y = 1 }, "corridor shielded"), "gamma")
    return self_gamma, transmitted_gamma
end

-- ---------------------------------------------------------------------------
-- 1. URANIUM WALL: EMITS ONTO ADJACENT TILE AND SHIELDS BRIGHT GAMMA BEHIND IT.
-- ---------------------------------------------------------------------------
local bare_self, bare_trans = measure_corridor("")
assert(bare_self == 0.0 and bare_trans > 0.0, "bare corridor has zero self-emit and positive gamma")

local uwall_self, uwall_trans = measure_corridor("(3, 1, \"uranium_wall\")")
assert(
    uwall_self > 1e-6,
    "uranium_wall must emit measurable gamma onto adjacent tile, got " .. tostring(uwall_self)
)
local uwall_ratio = (uwall_trans - uwall_self * 0.25) / bare_trans
assert(
    uwall_ratio > 0.004 and uwall_ratio < 0.02,
    "uranium_wall (568 kg/m2 U + 40 kg/m2 steel) must attenuate 1000 W gamma to ~0.89%, got "
        .. tostring(uwall_ratio)
)
assert(#t.script_errors() == 0, "Bench 1a uranium_wall corridor finished with zero script errors")

-- Verify girder + uranium_sheet (2) -> uranium_wall -> welder teardown -> girder + sheets.
t.world(
    [==[(
    name: "uranium wall construction bench",
    legend: {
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
            structures: [
                (1, 1, "player_spawn"),
                (2, 1, "girder"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    0,
    "free_build"
)
local builder = t.join()
t.run_ticks(2)

t.give(builder, "uranium_sheet")
t.run_ticks(2)
t.click(builder, 2, 1, (assert(t.target_at(builder, 2, 1, "girder"), "girder stands at (2, 1)")))
t.run_seconds(5.5)
assert(
    (assert(t.structure_at(2, 1), "uranium_wall built at (2, 1)")).id == "uranium_wall",
    "lining an anchored girder with uranium_sheet builds uranium_wall"
)

t.drop(builder)
t.run_ticks(2)
t.give(builder, "welder")
t.run_ticks(2)
t.use_self(builder)
t.run_ticks(2)
t.click(
    builder,
    2,
    1,
    (assert(t.target_at(builder, 2, 1, "uranium_wall"), "uranium_wall stands at (2, 1)"))
)
t.run_seconds(10.5)
assert(
    (assert(t.structure_at(2, 1), "girder restored at (2, 1)")).id == "girder",
    "welding uranium_wall leaves girder behind"
)
assert(
    t.item_at(2, 1, "uranium_sheet") ~= nil,
    "welding uranium_wall yields uranium_sheet on its tile"
)
assert(#t.script_errors() == 0, "Bench 1b uranium_wall build/slice finished with zero script errors")

-- ---------------------------------------------------------------------------
-- 2. URANIUM SHEET STACK SELF-SHIELDING SATURATION (50 SHEETS VS 1 SHEET) + ORE.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "uranium sheet self-shielding bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "rock")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#..#..#",
                "#..#..#",
                "#######",
            ],
            structures: [
                (1, 1, "player_spawn"),
                // Prying this uranium_floor yields an exact stack of 1 uranium_sheet at (2, 1).
                (2, 1, "uranium_floor"),
            ],
            items: [
                // Full 50-sheet stack at (5, 1) inside an isolated rock-walled bay.
                (5, 1, "uranium_sheet"),
                // Raw uranium_ore chunk at (5, 2) tested after stack check? Keep isolated bay below.
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0,
    "free_build"
)
local pryer = t.join()
t.run_ticks(2)

-- Pry uranium_floor at (2, 1) with crowbar -> leaves exactly 1 uranium_sheet on (2, 1).
t.give(pryer, "crowbar")
t.run_ticks(2)
t.click(pryer, 2, 1, (assert(t.target_at(pryer, 2, 1, "uranium_floor"), "uranium_floor at (2, 1)")))
t.run_ticks(4)
assert(t.structure_at(2, 1) == nil, "crowbar removes uranium_floor")
assert(t.item_at(2, 1, "uranium_sheet") ~= nil, "prying uranium_floor yields 1 uranium_sheet")

t.radiation_step_pass(1.0)
local rate_1 = kind_gy_s(require_read({ x = 2, y = 2 }, "1 m from 1 uranium_sheet"), "gamma")
local rate_50 = kind_gy_s(require_read({ x = 5, y = 2 }, "1 m from 50 uranium_sheets"), "gamma")

assert(rate_1 > 1e-6, "single uranium_sheet emits measurable gamma at 1 m: " .. tostring(rate_1))
assert(
    rate_50 > rate_1,
    "50-sheet stack must emit slightly more than 1 sheet: rate_50="
        .. tostring(rate_50)
        .. " rate_1="
        .. tostring(rate_1)
)
assert(
    rate_50 < 3.0 * rate_1,
    "50-sheet stack must saturate sub-linearly below 3x single sheet: rate_50="
        .. tostring(rate_50)
        .. " rate_1="
        .. tostring(rate_1)
)
local tau_1 = 0.007899 * 284.0
local expected_ratio = (1.0 - math.exp(-50.0 * tau_1)) / (1.0 - math.exp(-tau_1))
local actual_ratio = rate_50 / rate_1
assert(
    math.abs(actual_ratio - expected_ratio) < 0.02,
    "50-sheet stack ratio must match 1D slab self-shielding ("
        .. tostring(expected_ratio)
        .. "), got "
        .. tostring(actual_ratio)
)
assert(#t.script_errors() == 0, "Bench 2a sheet self-shielding finished with zero script errors")

-- Verify uranium_ore emits measurable gamma.
t.world(
    [==[(
    name: "uranium ore emit bench",
    legend: {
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
            items: [(3, 1, "uranium_ore")],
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
t.join()
t.tick()
t.radiation_step_pass(1.0)
local ore_gamma = kind_gy_s(require_read({ x = 2, y = 1 }, "1 m from uranium_ore"), "gamma")
assert(ore_gamma > 1e-6, "uranium_ore must emit measurable gamma at 1 m, got " .. tostring(ore_gamma))
assert(#t.script_errors() == 0, "Bench 2b uranium_ore finished with zero script errors")

-- ---------------------------------------------------------------------------
-- 3. URANIUM FLOOR, URANIUM DOOR, URANIUM WINDOW, AND WINDOW_URANIUM.
-- ---------------------------------------------------------------------------
-- 3a. uranium_door (closed emits + shields; open drops shielding to bare),
--     uranium_window (emits + shields), window_uranium (emits + shields).
local udoor_closed_self, udoor_closed_trans = measure_corridor("(3, 1, \"uranium_door\")")
local udoor_open_self, udoor_open_trans = measure_corridor(
    "(3, 1, \"uranium_door\", { \"open\": true })"
)
local uwin_self, uwin_trans = measure_corridor("(3, 1, \"uranium_window\")")
local wdir_self, wdir_trans = measure_corridor("(3, 1, \"window_uranium\", { \"dir\": \"west\" })")

assert(udoor_closed_self > 1e-6, "closed uranium_door emits gamma: " .. tostring(udoor_closed_self))
assert(
    udoor_closed_trans < bare_trans * 0.03,
    "closed uranium_door (474 kg/m2 U + 30 kg/m2 steel) must cut 1000 W gamma below 3%: "
        .. tostring(udoor_closed_trans / bare_trans)
)
assert(udoor_open_self > 1e-6, "open uranium_door still emits from retracted leaf")
assert(
    math.abs((udoor_open_trans - bare_trans) / bare_trans) < 0.01,
    "open uranium_door must drop shielding to zero: ratio="
        .. tostring(udoor_open_trans / bare_trans)
)

assert(uwin_self > 1e-6, "uranium_window emits gamma: " .. tostring(uwin_self))
local uwin_ratio = uwin_trans / bare_trans
assert(
    uwin_ratio > 0.15 and uwin_ratio < 0.30,
    "uranium_window must shield 1000 W gamma to ~20.7%, got " .. tostring(uwin_ratio)
)

assert(wdir_self > 1e-6, "window_uranium emits gamma: " .. tostring(wdir_self))
local wdir_ratio = wdir_trans / bare_trans
assert(
    wdir_ratio > 0.30 and wdir_ratio < 0.48,
    "window_uranium must shield 1000 W gamma to ~38.0%, got " .. tostring(wdir_ratio)
)
assert(#t.script_errors() == 0, "Bench 3a door/windows finished with zero script errors")

-- 3b. uranium_floor: 2-level vertical shielding + own emission.
t.world(
    [==[(
    name: "uranium floor 2-level bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "rock")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#..#..#",
                "#######",
            ],
        ),
        (
            rows: [
                "#######",
                "#..#..#",
                "#######",
            ],
            structures: [
                (1, 1, "player_spawn"),
                (5, 1, "uranium_floor"),
            ],
        ),
    ],
)]==],
    0,
    "free_build",
    { environment = "orbit" }
)
local sky_staff = t.join()
t.run_ticks(2)

-- Self-emission of uranium_floor on its own level before applying sky storm.
t.radiation_step_pass(1.0)
local ufloor_self = kind_gy_s(require_read({ x = 4, y = 1, z = 1 }, "adjacent to uranium_floor"), "gamma")
assert(
    ufloor_self > 1e-6,
    "uranium_floor must emit measurable gamma onto adjacent tile, got " .. tostring(ufloor_self)
)

-- Apply radiation_storm sky flux and compare level 0 under bare deck (1,1,0) vs uranium_floor (5,1,0).
local storm_ans = t.staff_action(sky_staff, "lunatic/tfs:weather_radiation_storm", {})
assert(storm_ans.ok, "weather_radiation_storm must succeed for floor bench")
t.radiation_step_pass(1.0)
local below_bare = kind_gy_s(require_read({ x = 1, y = 1, z = 0 }, "below bare deck"), "gamma")
local below_ufloor = kind_gy_s(require_read({ x = 5, y = 1, z = 0 }, "below uranium_floor"), "gamma")
assert(below_bare > 0.0 and below_ufloor > 0.0, "both lower tiles receive attenuated sky gamma")
local floor_ratio = below_ufloor / below_bare
local expected_floor_ratio = math.exp(-0.007899 * 284.0)
assert(
    math.abs(floor_ratio - expected_floor_ratio) < 0.02,
    "uranium_floor (284 kg/m2 U) must cut vertical gamma by exp(-mu*sigma) ~= "
        .. tostring(expected_floor_ratio)
        .. ", got "
        .. tostring(floor_ratio)
)
assert(#t.script_errors() == 0, "Bench 3b uranium_floor finished with zero script errors")

-- ---------------------------------------------------------------------------
-- 4. WASTE BARREL: RUPTURE (CROWBAR & MELEE STRIKE), SPILL, STEP/DUST/TOUCH
--    CONTAMINATION SPREAD, AND EXACT WORLD-WIDE MOLE CONSERVATION.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "waste barrel rupture and contamination bench",
    needs: ["gravity"],
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#.......#",
                "#.......#",
                "#########",
            ],
            structures: [
                (2, 1, "player_spawn"),
                (2, 3, "player_spawn"),
                (3, 2, "player_spawn"),
                (6, 2, "player_spawn"),
                (3, 1, "waste_barrel"),
                (3, 3, "waste_barrel"),
            ],
            items: [
                (2, 2, "wrench"),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local b4_players = { t.join(), t.join(), t.join(), t.join() }
t.run_seconds(1.0)
local breaker = assign_by_pos(b4_players, 2, 1)
local striker = assign_by_pos(b4_players, 2, 3)
local toucher = assign_by_pos(b4_players, 3, 2)
local scanner = assign_by_pos(b4_players, 6, 2)

-- Record conserved isotope totals across both intact barrels (2 * 0.01 = 0.02 mol Ra, 2 * 20 = 40 mol T2O).
local start_rad = radium_chain_total()
local start_t2o = t2o_equiv_total()
assert(
    math.abs(start_rad - 0.02) < 1e-8,
    "two intact waste barrels must hold 0.02 mol radium total, got " .. tostring(start_rad)
)
assert(
    math.abs(start_t2o - 40.0) < 1e-5,
    "two intact waste barrels must hold 40 mol tritiated_water total, got " .. tostring(start_t2o)
)

-- Intact steel drum blocks all beta outside and keeps deck dry.
t.radiation_step_pass(1.0)
local intact_read = require_read({ x = 4, y = 1 }, "adjacent to intact barrel A")
assert(
    kind_gy_s(intact_read, "beta") == 0.0,
    "intact waste_barrel steel wall must stop all beta emission"
)
assert(
    room_radium(3, 1) == 0.0 and room_t2o(3, 1) == 0.0,
    "intact waste_barrel tile starts clean"
)

-- Equip and turn ON scanner's Geiger counter.
t.give(scanner, "geiger_counter")
t.run_ticks(2)
t.use_self(scanner)
t.run_ticks(2)

-- Worker 1 breaks Barrel A at (3, 1) with a crowbar.
t.give(breaker, "crowbar")
t.run_ticks(2)
t.click(breaker, 3, 1, (assert(t.target_at(breaker, 3, 1, "waste_barrel"), "barrel A intact")))
t.run_ticks(4)
assert(
    (assert(t.structure_at(3, 1), "barrel A stands")).state == "broken",
    "crowbar breaks waste_barrel into broken state"
)
assert(
    room_radium(3, 1) > 1e-4,
    "ruptured barrel A spills solid radium dust onto its tile: " .. tostring(room_radium(3, 1))
)
assert(
    room_t2o(3, 1) > 0.25,
    "ruptured barrel A spills tritiated_water puddle onto its tile: " .. tostring(room_t2o(3, 1))
)

-- External radiation rises once steel shell breaks and liquid/dust spill openly.
t.radiation_step_pass(1.0)
local broken_read = require_read({ x = 4, y = 1 }, "adjacent to broken barrel A")
assert(
    kind_gy_s(broken_read, "gamma") > kind_gy_s(intact_read, "gamma"),
    "broken waste_barrel emits stronger gamma once steel shielding drops"
)
assert(
    kind_gy_s(broken_read, "beta") > 0.0,
    "broken waste_barrel allows tritiated_water beta to escape onto adjacent tile"
)

-- Worker 2 breaks Barrel B at (3, 3) with a melee toolbox strike (`attack.swing`).
t.give(striker, "toolbox")
t.run_ticks(2)
t.click(striker, 3, 3, (assert(t.target_at(striker, 3, 3, "waste_barrel"), "barrel B intact")))
t.run_ticks(4)
assert(
    (assert(t.structure_at(3, 3), "barrel B stands")).state == "broken",
    "melee toolbox strike breaks waste_barrel into broken state"
)
assert(
    room_radium(3, 3) > 1e-4 and room_t2o(3, 3) > 0.25,
    "melee-ruptured barrel B spills both radium dust and tritiated_water puddle"
)

-- Puddle step & dust pickup: breaker walks across spill tile (3, 1) onto clean tiles (4, 1) and (5, 1).
step_dir(breaker, "east", 3, 1)
step_dir(breaker, "east", 4, 1)
step_dir(breaker, "east", 5, 1)
assert(
    room_radium(4, 1) > 1e-6 and room_radium(5, 1) > 1e-7,
    "walking out of spilled radium dust sheds measurable radium trail onto clean tiles: (4,1)="
        .. tostring(room_radium(4, 1))
        .. " (5,1)="
        .. tostring(room_radium(5, 1))
)
assert(
    room_t2o_total(4, 1) > 1e-4,
    "walking out of spilled tritiated puddle sheds tritiated_water onto clean tile (4, 1): "
        .. tostring(room_t2o_total(4, 1))
)

-- Touch transfer: clean worker `toucher` at (3, 2) NEVER stepped in any puddle,
-- touches broken Barrel A at (3, 1) with an empty hand, then picks up & drops clean wrench at (4, 2).
step_dir(scanner, "west", 5, 2)
step_dir(scanner, "west", 4, 2)
-- Verify toucher starts clean before touching broken Barrel A.
t.messages(scanner)
t.click(scanner, 3, 2, t.body_target(scanner, toucher))
t.run_ticks(2)
assert(
    has_message(t.messages(scanner), "none detected."),
    "toucher starts completely clean before touching broken barrel"
)

t.click(toucher, 3, 1, (assert(t.target_at(toucher, 3, 1, "waste_barrel"), "toucher sees broken barrel A")))
t.run_ticks(2)

-- Scanner scans toucher: must now carry surface contamination transferred by touch!
t.messages(scanner)
t.click(scanner, 3, 2, t.body_target(scanner, toucher))
t.run_ticks(2)
local toucher_scan = t.messages(scanner)
assert(
    has_message(toucher_scan, "Surface contamination on")
        and (has_message(toucher_scan, "radium") or has_message(toucher_scan, "tritiated_water")),
    "touching broken waste_barrel must transfer conserved surface film onto clean worker: "
        .. table.concat(toucher_scan, " | ")
)

-- Toucher picks up and drops clean wrench at (2, 2) -> contaminates wrench by touch!
t.click(toucher, 2, 2, (assert(t.target_at(toucher, 2, 2, "wrench"), "clean wrench at (2, 2)")))
t.run_ticks(2)
assert(t.hands(toucher).held == "wrench", "toucher picked up wrench")
t.drop(toucher)
t.run_ticks(2)

-- Scanner steps east to (5, 2) to scan breaker at (5, 1) and dropped wrench at (3, 2).
step_dir(scanner, "east", 5, 2)
t.messages(scanner)
t.click(scanner, 5, 1, t.body_target(scanner, breaker))
t.run_ticks(2)
local breaker_scan = t.messages(scanner)
assert(
    has_message(breaker_scan, "Surface contamination on")
        and has_message(breaker_scan, "radium")
        and has_message(breaker_scan, "tritiated_water"),
    "worker who stepped through spill carries both radium dust and tritiated_water film: "
        .. table.concat(breaker_scan, " | ")
)

step_dir(scanner, "west", 4, 2)
t.messages(scanner)
t.click(scanner, 3, 2, (assert(t.target_at(scanner, 3, 2, "wrench"), "dropped wrench on (3, 2)")))
t.run_ticks(2)
local wrench_scan = t.messages(scanner)
assert(
    has_message(wrench_scan, "Surface contamination on wrench")
        and (has_message(wrench_scan, "radium") or has_message(wrench_scan, "tritiated_water")),
    "touch-contaminated worker transfers surface film onto touched wrench: "
        .. table.concat(wrench_scan, " | ")
)

-- Exact world-wide mole conservation across rupture, film coating, puddle step, and touch transfer!
local end_rad = radium_chain_total()
local end_t2o = t2o_equiv_total()
assert(
    math.abs(end_rad - start_rad) < 1e-8,
    "radium-chain moles must conserve across whole world: start="
        .. tostring(start_rad)
        .. " end="
        .. tostring(end_rad)
)
assert(
    math.abs(end_t2o - start_t2o) < 1e-5,
    "tritiated_water-equivalent moles must conserve across whole world: start="
        .. tostring(start_t2o)
        .. " end="
        .. tostring(end_t2o)
)
assert(#t.script_errors() == 0, "Bench 4 waste_barrel finished with zero script errors")

-- ---------------------------------------------------------------------------
-- 5. RADIATION LEAK EVENT STAFF ACTION + WRENCH & LIT-WELDER REPAIR.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "radiation leak event bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [
                (2, 1, "player_spawn"),
                (3, 1, "smes"),
                (2, 2, "airlock"),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    0,
    "free_build"
)
local engineer = t.join()
t.run_ticks(3)
t.messages(engineer)

local smes_info = assert(t.structure_at(3, 1), "smes stands at (3, 1)")
local smes_id = smes_info.entity

-- Baseline: zero radiation around smes.
t.radiation_step_pass(1.0)
assert(
    require_read({ x = 2, y = 1 }, "baseline near smes").rate_sv_s == 0.0,
    "smes emits zero radiation before radiation_leak_event"
)

-- Reject invalid body target cleanly.
local bad_target = t.staff_action(engineer, "lunatic/tfs:radiation_leak_event", {
    target = t.body_id(engineer),
})
assert(not bad_target.ok, "radiation_leak_event must refuse body targets")

-- Trigger radiation_leak_event on smes.
local leak_ans = t.staff_action(engineer, "lunatic/tfs:radiation_leak_event", {
    target = smes_id,
})
assert(
    leak_ans.ok,
    "radiation_leak_event must succeed on smes: refused=" .. tostring(leak_ans.refused)
)
t.tick()

local alert_msgs = t.messages(engineer)
assert(
    has_message(alert_msgs, "leak detected"),
    "crew receives Charter Command radiation leak notice: " .. table.concat(alert_msgs, " | ")
)
assert_no_raw_dose_units(alert_msgs)

t.radiation_step_pass(1.0)
local leak_read = require_read({ x = 2, y = 1 }, "adjacent to leaking smes")
assert(
    kind_gy_s(leak_read, "gamma") > 1e-4,
    "leaking smes must emit strong gamma radiation, got " .. tostring(kind_gy_s(leak_read, "gamma"))
)

-- Unlit welder refuses and leaves leak active.
t.give(engineer, "welder")
t.run_ticks(2)
t.messages(engineer)
t.click(engineer, 3, 1, (assert(t.target_at(engineer, 3, 1, "smes"), "engineer sees leaking smes")))
t.run_ticks(2)
assert(
    has_message(t.messages(engineer), "light the welding tool"),
    "unlit welder warns actor to light it before repairing leak"
)
t.radiation_step_pass(1.0)
assert(
    kind_gy_s(require_read({ x = 2, y = 1 }, "still leaking after unlit welder"), "gamma") > 1e-4,
    "unlit welder must not stop radiation leak"
)

-- Wrench repairs the leak and clears radiation back to zero!
t.drop(engineer)
t.run_ticks(2)
t.give(engineer, "wrench")
t.run_ticks(2)
t.messages(engineer)
t.click(engineer, 3, 1, (assert(t.target_at(engineer, 3, 1, "smes"), "engineer wrenches leaking smes")))
t.run_ticks(2)
assert(
    has_message(t.messages(engineer), "seal the radiation leak"),
    "wrench repair confirms sealing the leak"
)
t.radiation_step_pass(1.0)
assert(
    require_read({ x = 2, y = 1 }, "after wrench leak repair").rate_sv_s == 0.0,
    "wrench repair must stop radiation leak emission completely"
)

-- Trigger a second leak and verify a lit welder also repairs it cleanly!
local leak_ans_2 = t.staff_action(engineer, "lunatic/tfs:radiation_leak_event", {
    target = smes_id,
    args = { gamma_w = 5.0, beta_w = 2.0 },
})
assert(leak_ans_2.ok, "second radiation_leak_event must succeed")
t.radiation_step_pass(1.0)
assert(
    kind_gy_s(require_read({ x = 2, y = 1 }, "second leak active"), "gamma") > 1e-4,
    "second leak emits strong gamma"
)
t.drop(engineer)
t.run_ticks(2)
local welder_target = assert(t.target_at(engineer, 2, 1, "welder"), "dropped welder at (2, 1)")
t.click(engineer, 2, 1, welder_target)
t.run_ticks(2)
t.use_self(engineer)
t.run_ticks(2)
t.click(engineer, 3, 1, (assert(t.target_at(engineer, 3, 1, "smes"), "engineer welds leaking smes")))
t.run_ticks(2)
t.radiation_step_pass(1.0)
assert(
    require_read({ x = 2, y = 1 }, "after lit welder leak repair").rate_sv_s == 0.0,
    "lit welder repair must stop radiation leak emission completely"
)

-- Non-shadowing sanity check: clicking non-leaking unpowered airlock with empty hand still
-- reaches airlock's own unpowered handler cleanly.
t.drop(engineer)
t.run_ticks(2)
t.messages(engineer)
t.click(engineer, 2, 2, (assert(t.target_at(engineer, 2, 2, "airlock"), "non-leaking airlock")))
t.run_ticks(2)
assert(
    #t.messages(engineer) > 0,
    "non-leaking airlock interaction must remain unshadowed by leak repair handlers"
)
assert(#t.script_errors() == 0, "Bench 5 radiation_leak_event finished with zero script errors")
