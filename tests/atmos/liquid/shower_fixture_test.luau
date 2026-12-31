local conduit_matter = require("@helpers/conduit_matter")
local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")

-- Wall-mounted decontamination shower ATMOS pipe fixture spec:
--   1. Default `l1` pipe connection (no `"channel"` map override): bare-hand
--      click toggles ON/OFF, drains liquid from the `l1` supply pipenet onto
--      the tile, and stops draining when turned OFF or empty.
--   2. Wrench+LMB opens `view.kind == "shower"` with defaults
--      (`flow_lpm == 10`, `heater_on == false`, `temp_c == 40`); `flow_lpm = 0`
--      stops discharge; `flow_lpm = 50` discharges ~5x `flow_lpm = 10`;
--      out-of-range inputs (`-5`, `999`, `0`, `150`) clamp to `[0, 50]` and
--      `[1, 99]`.
--   3. Inline electric heater: unpowered + `heater_on = true` stays cold with
--      `draw_w == 0`; powered + `heater_on = false` stays cold with
--      `draw_w == 0`; powered + `heater_on = true` (`40 C`, `80 C`) heats
--      discharged liquid proportionally to `C_flow * dT` and updates `draw_w`
--      on the panel and bus; returns `draw_w == 0` when turned off, heater off,
--      pipe dry, or supply already at/above setpoint.
--   4. Physical-only manipulation guard: `station_ai` (Silicon lacking
--      `manipulation`) is refused on click and wrench with the manual-only
--      message and never sees the shower in its network directory; an
--      `android_shell` (with arms / `manipulation`) toggles and configures
--      normally.

local FLOW_FIELD = "lunatic/tfs:shower_flow_lpm"
local HEATER_FIELD = "lunatic/tfs:shower_heater_on"
local TEMP_FIELD = "lunatic/tfs:shower_temp_c"
local AI_CHANNEL = "station_ai"

local function format_script_errors(errors: { SpecScriptError }): string
    local parts: { string } = {}
    for _, err in errors do
        parts[#parts + 1] = err.file .. ": " .. err.why .. " (x" .. tostring(err.count) .. ")"
    end
    return table.concat(parts, "; ")
end

local function assert_no_script_errors(stage: string): ()
    local errors = t.script_errors()
    assert(#errors == 0, stage .. ": script errors: " .. format_script_errors(errors))
end

local function has_message(messages: { string }, needle: string): boolean
    for _, line in messages do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function assign_by_pos(players: { number }, want_x: number, want_y: number): number
    for _, candidate in players do
        local px, py = t.pos(candidate)
        if px == want_x and py == want_y then
            return candidate
        end
    end
    error("no player spawned at (" .. tostring(want_x) .. ", " .. tostring(want_y) .. ")")
end

local function must_structure(x: number, y: number): SpecStructureAt
    local found = t.structure_at(x, y)
    if found == nil then
        error("expected structure at (" .. tostring(x) .. ", " .. tostring(y) .. ")")
    end
    return found
end

local function room_water_l(x: number, y: number): number
    local liquid = t.room_liquid(x, y)
    return if liquid ~= nil then (liquid.water or 0.0) else 0.0
end

local function area_water_l(x1: number, y1: number, x2: number, y2: number): number
    local sum = 0.0
    for y = y1, y2 do
        for x = x1, x2 do
            sum += room_water_l(x, y)
        end
    end
    return sum
end

local function dewar_water_mol(x: number, y: number): number
    local v = t.vessel_at(x, y, "dewar")
    if v == nil then
        error("expected dewar at (" .. tostring(x) .. ", " .. tostring(y) .. ")")
    end
    local water = v.contents.water
    return if water ~= nil then (water.liquid or 0.0) else 0.0
end

local function shower_panel_data(player: number): ui_controls.Record
    local state = ui_controls.state(player)
    assert(state.document == "script", "expected script document for shower panel")
    local data = ui_controls.record(state.data)
    assert(data.kind == "shower", "expected shower panel kind, got " .. tostring(data.kind))
    return data
end

local function shower_draw_w(player: number): number
    local live = ui_controls.live(ui_controls.state(player))
    local prop = live.draw_w
    if type(prop) ~= "table" then
        return 0.0
    end
    local rec = ui_controls.record(prop)
    return if type(rec.value) == "number" then rec.value else 0.0
end

local function press_shower_control(player: number, suffix: string): ()
    local scope = assert(t.ui_document(player), "shower document must be open")
    ui_controls.press(player, suffix, nil, scope)
    t.run_ticks(2)
end

local function edit_shower_dial(player: number, field: string, raw_value: string): ()
    t.run_seconds(0.6)
    local scope = assert(t.ui_document(player), "shower document must be open")
    local suffix = "/set/" .. field .. "/value"
    local node = ui_controls.node(player, suffix, scope)
    t.ui_edit(player, node.id, raw_value)
    t.ui_press(player, node.id, "change")
    t.run_ticks(2)
end

local function open_with_wrench(player: number, x: number, y: number): ui_controls.Record
    if t.hands(player).held ~= "wrench" then
        t.give(player, "wrench")
        t.run_ticks(2)
    end
    assert(t.hands(player).held == "wrench", "player holds wrench")
    local target = assert(t.target_at(player, x, y, "shower"), "player sees shower")
    t.click(player, x, y, target)
    t.run_ticks(2)
    return shower_panel_data(player)
end

local function toggle_bare_hand(player: number, x: number, y: number): ()
    if t.hands(player).held ~= nil then
        t.drop(player)
        t.run_ticks(2)
    end
    local target = assert(t.target_at(player, x, y, "shower"), "player sees shower")
    t.click(player, x, y, target)
    t.run_ticks(2)
end

-- ---------------------------------------------------------------------------
-- 1. DEFAULT `l1` CONNECTION, BARE-HAND ON/OFF, AND FULL DRAIN.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "shower default l1 bench",
    needs: ["gravity"],
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        // Small 0.5 L water charge (~27.75 mol) so the bench drains completely.
        "small_water": (
            rows: [("water", 27.7546489)],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [
                (2, 1, "player_spawn"),
                // No `"channel"` property: verifies default `l1` connection.
                (2, 1, "shower", { "mount": "north", "pipe": "east" }),
                (5, 1, "connector_port", { "pipe": "west", "channel": "l1" }),
                (5, 1, "dewar", { "blend": "small_water" }),
            ],
            conduits: [
                (x: 3, y: 1, conduit: "pipe", channel: "l1", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l1", kind: "standard", facing: 15),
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
t.set_round_flag("lunatic/tfs:breathing", false)

local p1 = t.join()
t.run_seconds(1.5)
assert(must_structure(2, 1).state == "off", "shower starts off")
assert(room_water_l(2, 1) == 0.0, "shower tile starts dry")
local l1_start = dewar_water_mol(5, 1)
assert(l1_start > 20.0, "dewar feeds default l1 line: " .. tostring(l1_start))

-- Bare-hand click ON drains liquid from the l1 pipenet onto the tile.
toggle_bare_hand(p1, 2, 1)
assert(must_structure(2, 1).state == "on", "bare-hand click turns shower on")
t.run_seconds(1.5)
local mid_floor_l = room_water_l(2, 1)
local mid_dewar_mol = dewar_water_mol(5, 1)
assert(mid_floor_l > 0.05, "l1 shower discharged liquid onto floor: " .. tostring(mid_floor_l))
assert(mid_dewar_mol < l1_start - 1.0, "l1 supply dewar lost liquid while shower ran")

local function pipe_water_mol(x: number, y: number): number
    local liq = conduit_matter.liquid(x, y)
    return if liq ~= nil then (liq.water or 0.0) else 0.0
end

-- Bare-hand click OFF stops further discharge immediately (sum across room so
-- gravity spreading between floor tiles does not look like new spray; standing
-- liquid may evaporate while off, so floor volume must never rise).
toggle_bare_hand(p1, 2, 1)
assert(must_structure(2, 1).state == "off", "bare-hand click turns shower off")
local off_floor_l = area_water_l(1, 1, 5, 2)
local off_dewar_mol = dewar_water_mol(5, 1)
local off_pipe_mol = pipe_water_mol(3, 1)
t.run_seconds(2.5)
local after_off_floor_l = area_water_l(1, 1, 5, 2)
assert(
    after_off_floor_l <= off_floor_l + 1e-4,
    "off shower stops discharging liquid onto floor: before="
        .. tostring(off_floor_l)
        .. " after="
        .. tostring(after_off_floor_l)
)
assert(
    math.abs(dewar_water_mol(5, 1) - off_dewar_mol) < 1e-3,
    "off shower stops draining l1 supply dewar"
)
assert(
    math.abs(pipe_water_mol(3, 1) - off_pipe_mol) < 1e-3,
    "off shower stops draining l1 pipe"
)

-- Turning back ON drains the remaining l1 pipenet completely dry.
toggle_bare_hand(p1, 2, 1)
t.run_seconds(18.0)
local end_pipe = conduit_matter.liquid(3, 1)
local end_pipe_water = if end_pipe ~= nil then (end_pipe.water or 0.0) else 0.0
assert(
    dewar_water_mol(5, 1) < 0.25 and end_pipe_water < 1e-2,
    "l1 shower drained its supply pipenet dry: dewar="
        .. tostring(dewar_water_mol(5, 1))
        .. " pipe="
        .. tostring(end_pipe_water)
)
assert_no_script_errors("bench 1 default l1")

-- ---------------------------------------------------------------------------
-- 2. WRENCH+LMB CONFIG PANEL: DEFAULTS, 0 VS 10 VS 50 L/MIN, AND CLAMPING.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "shower config bench",
    needs: ["gravity"],
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "water_500l": (
            rows: [("water", 27754.6489)],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [
                (2, 1, "player_spawn"),
                (2, 1, "shower", { "mount": "north", "pipe": "east" }),
                (5, 1, "connector_port", { "pipe": "west", "channel": "l1" }),
                (5, 1, "dewar", { "blend": "water_500l" }),
            ],
            conduits: [
                (x: 3, y: 1, conduit: "pipe", channel: "l1", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l1", kind: "standard", facing: 15),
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
t.set_round_flag("lunatic/tfs:breathing", false)

local p2 = t.join()
t.run_seconds(1.5)
local shower2 = must_structure(2, 1).entity

local panel2 = open_with_wrench(p2, 2, 1)
assert(panel2.flow_lpm == 10, "default flow_lpm is 10, got " .. tostring(panel2.flow_lpm))
assert(panel2.heater_on == false, "default heater_on is false")
assert(panel2.temp_c == 40, "default temp_c is 40, got " .. tostring(panel2.temp_c))
assert(panel2.flow_min == 0 and panel2.flow_max == 50, "flow bounds are 0..50 L/min")
assert(panel2.temp_min == 1 and panel2.temp_max == 99, "temp bounds are 1..99 C")

-- Out-of-range inputs clamp cleanly to [0, 50] and [1, 99].
edit_shower_dial(p2, "flow_lpm", "-5")
assert_no_script_errors("bench 2 flow_lpm -5")
assert(
    t.field(shower2, FLOW_FIELD) == 0,
    "flow_lpm clamps -5 to 0, got field="
        .. tostring(t.field(shower2, FLOW_FIELD))
        .. " msgs="
        .. table.concat(t.messages(p2), " | ")
)
edit_shower_dial(p2, "flow_lpm", "999")
assert(t.field(shower2, FLOW_FIELD) == 50, "flow_lpm clamps 999 to 50")
edit_shower_dial(p2, "temp_c", "0")
assert(t.field(shower2, TEMP_FIELD) == 1, "temp_c clamps 0 to 1")
edit_shower_dial(p2, "temp_c", "150")
assert(t.field(shower2, TEMP_FIELD) == 99, "temp_c clamps 150 to 99")

-- flow_lpm = 0 stops discharge even when the valve is ON.
edit_shower_dial(p2, "flow_lpm", "0")
t.ui_close(p2)
t.run_ticks(2)
toggle_bare_hand(p2, 2, 1)
assert(must_structure(2, 1).state == "on", "shower turns on at 0 L/min")
local zero_start = dewar_water_mol(5, 1)
t.run_seconds(3.5)
assert(
    math.abs(dewar_water_mol(5, 1) - zero_start) < 1e-3,
    "0 L/min shower discharges zero liquid"
)

-- Compare 10 L/min vs 50 L/min discharge rates cleanly from OFF -> ON -> OFF.
toggle_bare_hand(p2, 2, 1)
assert(must_structure(2, 1).state == "off", "shower turned off before 10 L/min run")
open_with_wrench(p2, 2, 1)
edit_shower_dial(p2, "flow_lpm", "10")
t.ui_close(p2)
t.run_ticks(2)
local mol_10_start = dewar_water_mol(5, 1)
toggle_bare_hand(p2, 2, 1)
t.run_seconds(5.5)
toggle_bare_hand(p2, 2, 1)
t.run_seconds(1.5)
local mol_10_drop = mol_10_start - dewar_water_mol(5, 1)

open_with_wrench(p2, 2, 1)
edit_shower_dial(p2, "flow_lpm", "50")
t.ui_close(p2)
t.run_ticks(2)
local mol_50_start = dewar_water_mol(5, 1)
toggle_bare_hand(p2, 2, 1)
t.run_seconds(5.5)
toggle_bare_hand(p2, 2, 1)
t.run_seconds(1.5)
local mol_50_drop = mol_50_start - dewar_water_mol(5, 1)

assert(mol_10_drop > 25.0, "10 L/min discharged water over 5.5 s: " .. tostring(mol_10_drop))
local flow_ratio = mol_50_drop / mol_10_drop
assert(
    flow_ratio > 4.2 and flow_ratio < 5.8,
    "50 L/min discharges ~5x 10 L/min: drop10="
        .. tostring(mol_10_drop)
        .. " drop50="
        .. tostring(mol_50_drop)
        .. " ratio="
        .. tostring(flow_ratio)
)
assert_no_script_errors("bench 2 config and clamping")

-- ---------------------------------------------------------------------------
-- 3. INLINE ELECTRIC HEATER: POWER, TEMPERATURE, DEMAND, AND ZERO-DRAW CASES.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "shower heater bench",
    needs: ["gravity"],
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (
            composition: (components: [(component: "station_base"), (component: "floor_tiles")]),
            fixture: Some(Generator),
        ),
    },
    blends: {
        "water_cold": (
            rows: [("water", 27754.6489)],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "##########",
                "#G...#...#",
                "#....#...#",
                "#....#...#",
                "#....#...#",
                "##########",
            ],
            structures: [
                (2, 2, "apn"),
                (4, 1, "player_spawn"),
                (4, 1, "shower", { "mount": "north", "pipe": "south" }),
                // Powered main shower feed.
                (4, 4, "connector_port", { "pipe": "north", "channel": "l1" }),
                (4, 4, "dewar", { "blend": "water_cold" }),
            ],
            conduits: [
                // Power: generator (1,1) -> APN (2,2) -> room circuit l1 -> shower (4,1).
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                // Powered shower l1 water supply: dewar (4,4) -> (4,3) -> (4,2) -> shower (4,1).
                (x: 4, y: 2, conduit: "pipe", channel: "l1", kind: "standard", facing: 15),
                (x: 4, y: 3, conduit: "pipe", channel: "l1", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local p3 = t.join()
t.run_seconds(3.0)
assert(assert(assert(t.store_at(2, 2)).delivering).environment == true, "APN delivers environment power")
assert(t.network_feed(4, 1, "power", "environment") == "l1", "powered shower tile receives l1 feed")

-- Powered + heater OFF flows cold with draw_w == 0.
local shower3 = must_structure(4, 1).entity
local temp_cold_before = t.room_temperature(4, 1)
assert(temp_cold_before ~= nil, "powered shower room has temperature")
open_with_wrench(p3, 4, 1)
assert(shower_draw_w(p3) == 0.0, "idle powered shower draws 0 W")
t.ui_close(p3)
toggle_bare_hand(p3, 4, 1)
t.run_seconds(2.5)
local temp_unheated = t.room_temperature(4, 1) or 0.0
open_with_wrench(p3, 4, 1)
assert(shower_draw_w(p3) == 0.0, "heater OFF draws 0 W while flowing")
assert(
    temp_unheated <= (temp_cold_before or 0.0) + 0.5,
    "heater OFF does not heat room: before="
        .. tostring(temp_cold_before)
        .. " after="
        .. tostring(temp_unheated)
)

-- Powered + heater ON at 40 C heats flowing liquid and bills draw_w ~ Q / dt.
press_shower_control(p3, "/toggle/heater_on/switch")
assert(t.field(shower3, HEATER_FIELD) == true, "heater toggled ON")
t.run_seconds(2.5)
local draw_40 = shower_draw_w(p3)
local temp_40 = t.room_temperature(4, 1) or 0.0
assert(draw_40 > 5000.0 and draw_40 < 30000.0, "40 C heater draws realistic ~14 kW: " .. tostring(draw_40))
assert(
    temp_40 > temp_unheated + 1.0,
    "40 C heater raises discharged room/liquid temperature: unheated="
        .. tostring(temp_unheated)
        .. " heated40="
        .. tostring(temp_40)
)

-- Raising setpoint to 80 C (~3x delta T from ~20 C) scales draw_w ~3x and heats harder.
edit_shower_dial(p3, "temp_c", "80")
t.run_seconds(2.5)
local draw_80 = shower_draw_w(p3)
local temp_80 = t.room_temperature(4, 1) or 0.0
local heat_ratio = draw_80 / draw_40
assert(
    heat_ratio > 2.5 and heat_ratio < 3.5,
    "80 C heater scales draw ~3x over 40 C: d40="
        .. tostring(draw_40)
        .. " d80="
        .. tostring(draw_80)
        .. " ratio="
        .. tostring(heat_ratio)
)
assert(temp_80 > temp_40 + 2.0, "80 C heater heats further past 40 C")

-- Turning heater OFF returns draw_w to 0.
press_shower_control(p3, "/toggle/heater_on/switch")
assert(t.field(shower3, HEATER_FIELD) == false, "heater toggled OFF")
t.run_ticks(2)
assert(shower_draw_w(p3) == 0.0, "turning heater OFF resets draw_w to 0")

-- Turning heater back ON then turning shower OFF returns draw_w to 0.
press_shower_control(p3, "/toggle/heater_on/switch")
t.run_seconds(1.5)
assert(shower_draw_w(p3) > 5000.0, "heater resumes drawing when turned back on")
t.ui_close(p3)
toggle_bare_hand(p3, 4, 1)
assert(must_structure(4, 1).state == "off", "shower turned off")
open_with_wrench(p3, 4, 1)
assert(shower_draw_w(p3) == 0.0, "turning shower OFF resets draw_w to 0")

t.ui_close(p3)
assert_no_script_errors("bench 3 part a")

-- Dedicated unpowered + hot-supply + dry-pipe heater checks.
t.world(
    [==[(
    name: "shower heater zero-draw bench",
    needs: ["gravity"],
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (
            composition: (components: [(component: "station_base"), (component: "floor_tiles")]),
            fixture: Some(Generator),
        ),
    },
    blends: {
        "water_cold": (
            rows: [("water", 27754.6489)],
            temperature_k: 293.15,
            amount: total,
        ),
        "water_hot": (
            rows: [("water", 27754.6489)],
            temperature_k: 328.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "##############",
                "#G..#...#...##",
                "#...#...#...##",
                "#............#",
                "##############",
            ],
            structures: [
                (2, 2, "apn"),
                // Hot-supply powered shower (55 C water, setpoint 40 C -> 0 W).
                (3, 1, "player_spawn"),
                (3, 1, "shower", { "mount": "north", "pipe": "south" }),
                (3, 2, "connector_port", { "pipe": "north", "channel": "l1" }),
                (3, 2, "dewar", { "blend": "water_hot" }),
                // Unpowered cold shower (heater ON -> 0 W, stays cold).
                (6, 1, "player_spawn"),
                (6, 1, "shower", { "mount": "north", "pipe": "south" }),
                (6, 2, "connector_port", { "pipe": "north", "channel": "l1" }),
                (6, 2, "dewar", { "blend": "water_cold" }),
                // Dry powered shower (heater ON -> 0 W).
                (10, 1, "player_spawn"),
                (10, 1, "shower", { "mount": "north" }),
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local z_players = { t.join(), t.join(), t.join() }
t.run_seconds(3.0)
local p_hot = assign_by_pos(z_players, 3, 1)
local p_unpow = assign_by_pos(z_players, 6, 1)
local p_dry = assign_by_pos(z_players, 10, 1)

-- Hot supply (55 C >= 40 C setpoint): heater ON draws 0 W.
open_with_wrench(p_hot, 3, 1)
press_shower_control(p_hot, "/toggle/heater_on/switch")
t.ui_close(p_hot)
toggle_bare_hand(p_hot, 3, 1)
t.run_seconds(2.5)
open_with_wrench(p_hot, 3, 1)
assert(shower_draw_w(p_hot) == 0.0, "liquid already above 40 C setpoint draws 0 W")
t.ui_close(p_hot)

-- Unpowered shower: heater ON flows cold with 0 W draw.
local unpow_temp0 = t.room_temperature(6, 1) or 0.0
local unpow_panel = open_with_wrench(p_unpow, 6, 1)
assert(unpow_panel.powered == false, "isolated shower reports unpowered")
press_shower_control(p_unpow, "/toggle/heater_on/switch")
t.ui_close(p_unpow)
toggle_bare_hand(p_unpow, 6, 1)
t.run_seconds(2.5)
assert(room_water_l(6, 1) > 0.05, "unpowered shower still flows cold liquid")
open_with_wrench(p_unpow, 6, 1)
assert(shower_draw_w(p_unpow) == 0.0, "unpowered shower draws 0 W even with heater ON")
assert(
    (t.room_temperature(6, 1) or 0.0) <= unpow_temp0 + 0.5,
    "unpowered shower does not heat water"
)
t.ui_close(p_unpow)

-- Dry pipe: heater ON draws 0 W.
open_with_wrench(p_dry, 10, 1)
press_shower_control(p_dry, "/toggle/heater_on/switch")
t.ui_close(p_dry)
toggle_bare_hand(p_dry, 10, 1)
t.run_seconds(2.5)
open_with_wrench(p_dry, 10, 1)
assert(shower_draw_w(p_dry) == 0.0, "dry pipe draws 0 W even with heater ON")
t.ui_close(p_dry)
assert_no_script_errors("bench 3 zero-draw cases")

-- ---------------------------------------------------------------------------
-- 4. PHYSICAL-ONLY GUARD: `station_ai` REFUSED, `android_shell` ALLOWED.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "shower silicon guard bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (
            composition: (components: [(component: "station_base"), (component: "floor_tiles")]),
            fixture: Some(Generator),
        ),
        'o': (
            composition: (components: [(component: "station_base"), (component: "floor_tiles")]),
            fixture: Some(Outlet),
        ),
    },
    blends: {
        "water_500l": (
            rows: [("water", 27754.6489)],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "############",
                "#G.........#",
                "#...o......#",
                "#..........#",
                "############",
            ],
            structures: [
                (2, 1, "apn"),
                (5, 2, "access_point", { "device_link_1": "network_card" }),
                (5, 2, "player_spawn", { "jobs": "ai" }),
                (7, 2, "player_spawn"),
                (5, 1, "shower", { "mount": "north", "pipe": "east" }),
                (8, 1, "connector_port", { "pipe": "west", "channel": "l1" }),
                (8, 1, "dewar", { "blend": "water_500l" }),
            ],
            machines: [(4, 2, "network_router", { "device_link_1": "network_card" })],
            mobs: [(6, 1, "android_shell")],
            items: [
                (7, 2, "laptop"),
                (6, 2, "wrench"),
            ],
            links: [(4, 2, 5, 2)],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l1", kind: "standard", facing: 15),
                (x: 7, y: 1, conduit: "pipe", channel: "l1", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        "............",
        "............",
        "............",
        "............",
        "............",
    ],
)]==],
    0,
    "space_station"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local ai = t.join("ai")
assert(assert(t.body(ai)).plan == "station_ai", "AI job seats station_ai")
local op = t.join("assistant")
assert(assert(t.body(op)).plan == "human", "assistant seats human operator")
t.run_seconds(3.0)

-- Shower must never appear in the Station AI's remote network directory.
t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)
local ai_panel = ui_controls.record(assert(t.ui(ai, AI_CHANNEL), "AI panel open"))
local ai_data = ui_controls.record(ai_panel.data)
for _, device in ui_controls.rows(ai_data.devices) do
    assert(
        not (device.x == 5 and device.y == 1),
        "shower must be absent from Station AI network device list"
    )
end

-- Station AI lacks manual manipulation: bare-hand click refuses (station_ai has no hands).
local shower4 = must_structure(5, 1).entity
t.messages(ai)
local ai_shower = assert(t.target_at(ai, 5, 1, "shower"), "AI sees adjacent shower")
t.click(ai, 5, 1, ai_shower)
t.run_ticks(2)
local ai_bare_msgs = t.messages(ai)
assert(must_structure(5, 1).state == "off", "station_ai cannot toggle shower on")
assert(t.ui(ai) == nil, "station_ai cannot open shower config panel")
assert(
    has_message(ai_bare_msgs, "manual"),
    "station_ai bare-hand refusal mentions manual operation: " .. table.concat(ai_bare_msgs, " | ")
)
assert(t.field(shower4, FLOW_FIELD) == nil and t.field(shower4, HEATER_FIELD) == nil, "AI left shower config untouched")

-- Human operator drives `android_shell` via laptop app; the shell has arms and
-- `manipulation`, so it can toggle the shower ON and OFF and open/use config.
laptop.ready(op, 7, 2)
local shell_target = assert(t.target_at(op, 6, 1, "name:android shell"), "operator sees android shell")
t.click(op, 6, 1, shell_target)
t.run_ticks(2)
t.use_self(op)
t.run_ticks(2)
local desk = ui_controls.record(assert(t.ui(op), "laptop open"))
local desk_script = if desk.script then ui_controls.record(desk.script) else desk
local apps = ui_controls.record(desk_script.data).apps
local android_uid: number? = nil
assert(type(apps) == "table", "laptop apps present")
for _, row in ui_controls.rows(apps) do
    if row.app_id == "android" then
        android_uid = ui_controls.number(row.uid)
    end
end
assert(android_uid ~= nil, "android app found on laptop")
local lap_scope = assert(t.ui_document(op), "laptop document scope")
t.ui_press(op, "doc/" .. lap_scope.document .. "/" .. lap_scope.generation .. "/app/" .. tostring(android_uid) .. "/launch")
t.run_ticks(3)
assert(t.remote(op) ~= nil, "operator is driving android_shell")

local shell_shower = assert(t.remote_target_at(op, 5, 1, "shower"), "android_shell sees shower")
t.remote_click(op, 5, 1, shell_shower)
t.run_ticks(2)
assert(must_structure(5, 1).state == "on", "android_shell with arms toggles shower ON")

t.remote_click(op, 5, 1, (assert(t.remote_target_at(op, 5, 1, "shower"), "android_shell sees active shower")))
t.run_ticks(2)
assert(must_structure(5, 1).state == "off", "android_shell toggles shower OFF")

-- Pick up wrench with android_shell and configure shower.
local shell_wrench = assert(t.remote_target_at(op, 6, 2, "wrench"), "android_shell sees wrench")
t.remote_click(op, 6, 2, shell_wrench)
t.run_ticks(2)
t.remote_click(op, 5, 1, (assert(t.remote_target_at(op, 5, 1, "shower"), "android_shell sees shower for wrench")))
t.run_ticks(3)
t.remote_ui_press(op, "heater_on", nil)
t.run_ticks(3)
assert(t.field(shower4, HEATER_FIELD) == true, "android_shell toggled shower heater ON")
t.run_seconds(0.6)
t.remote_ui_press(op, "flow_lpm", '{"value":"25"}')
t.run_ticks(3)
assert(t.field(shower4, FLOW_FIELD) == 25, "android_shell configured shower flow to 25 L/min")
assert_no_script_errors("bench 4 silicon guard")
