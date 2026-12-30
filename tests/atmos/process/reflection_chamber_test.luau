local conduit_matter = require("@helpers/conduit_matter")
local ui_controls = require("@helpers/ui_controls")

local function has_item(x: number, y: number, id: string): boolean
    for _, name in ipairs(t.items_at(x, y)) do
        if name == id then
            return true
        end
    end
    return false
end

local function has_layer(p: number, x: number, y: number, sprite: string): boolean
    local drawn = t.layers(p, assert(t.target_at(p, x, y, "reflection_chamber")))
    for _, ov in ipairs(drawn) do
        if ov == sprite then
            return true
        end
    end
    return false
end

local function pick_up(p: number, x: number, y: number, id: string)
    local target = assert(t.target_at(p, x, y, id), "expected item " .. id)
    t.click(p, x, y, target)
    t.run_ticks(2)
    assert(t.hands(p).held == id, "expected to hold " .. id)
end

local function click_structure(p: number, x: number, y: number, id: string)
    local target = assert(t.target_at(p, x, y, id), "expected structure " .. id)
    t.click(p, x, y, target)
    t.run_ticks(2)
end

local function toggle_chamber(player: number)
    if t.ui_document(player) == nil then
        click_structure(player, 2, 2, "reflection_chamber")
    end
    assert(t.ui_document(player) ~= nil, "the chamber's tank window opens")
    ui_controls.script_action(player, "toggle_power")
    t.run_ticks(2)
end

-- ---------------------------------------------------------------------------
-- 1. East/West Layer-3 coupling, North/South + Layer-1/2 isolation, no rotation
-- ---------------------------------------------------------------------------
local COUPLING_WORLD = [==[(
    name: "reflection chamber coupling",
    blends: {
        "uf6_charge": (
            rows: [("uf6:gas", 40.0)],
            temperature_k: 380.0,
            amount: total,
        ),
    },
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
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
            conduits: [
                (x: 1, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l1", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            items: [(2, 1, "multitool")],
            structures: [
                (1, 1, "player_spawn"),
                (2, 2, "reflection_chamber", { "blend": "uf6_charge" }),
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
)]==]

t.world(COUPLING_WORLD, 0)
local p1 = t.join()
t.tick()

assert(bit32.band(assert(t.conduit_joined(1, 2, "pipe", "l3")), 4) ~= 0, "west l3 joins east to chamber")
assert(bit32.band(assert(t.conduit_joined(3, 2, "pipe", "l3")), 8) ~= 0, "east l3 joins west to chamber")
assert(t.conduit_joined(2, 1, "pipe", "l3") == 0, "north l3 stays unjoined")
assert(t.conduit_joined(2, 3, "pipe", "l3") == 0, "south l3 stays unjoined")
assert(t.conduit_joined(3, 2, "pipe", "l2") == 0, "east l2 stays unjoined")
assert(t.conduit_joined(3, 2, "pipe", "l1") == 0, "east l1 stays unjoined")

local chamber_entity = assert(t.structure_at(2, 2)).entity
assert(has_layer(p1, 2, 2, "pipe_intact_l3_8"), "connected west port draws west l3 pipe stub")
assert(has_layer(p1, 2, 2, "pipe_intact_l3_4"), "connected east port draws east l3 pipe stub")
assert(has_layer(p1, 2, 2, "reflection_chamber_flange_west"), "connected west port draws west flange cap")
assert(has_layer(p1, 2, 2, "reflection_chamber_flange_east"), "connected east port draws east flange cap")
assert(t.device_port_pressure(chamber_entity, 0) ~= nil, "west port 0 exists")
assert(t.device_port_pressure(chamber_entity, 1) ~= nil, "east port 1 exists")
assert(t.device_port_pressure(chamber_entity, 2) == nil, "only two axis ports exist")

local chamber_target = assert(t.target_at(p1, 2, 2, "reflection_chamber"))
for _, hint in ipairs(t.action_hints(p1, chamber_target)) do
    assert(
        hint.gesture ~= "alt_primary" and hint.gesture ~= "alt_secondary",
        "reflection_chamber exposes no rotation gesture"
    )
end
local ok_alt1 = pcall(t.use_item, p1, chamber_target, "alt_primary")
local ok_alt2 = pcall(t.use_item, p1, chamber_target, "alt_secondary")
assert(not ok_alt1 and not ok_alt2, "unoffered rotation gestures are rejected")
t.tick()
assert(bit32.band(assert(t.conduit_joined(1, 2, "pipe", "l3")), 4) ~= 0, "west l3 still joined after alt-click")
assert(t.conduit_joined(2, 1, "pipe", "l3") == 0, "north l3 still unjoined after alt-click")

-- A placed chamber starts switched off: its charge can flow, and only UF6's
-- own 25 W/mol (~0.19 K/s) decay heat warms it until a player engages it.
local ex_off = assert(t.examine(p1, 2, 2, chamber_target))
assert(table.concat(ex_off.lines, " "):find("switched off", 1, true) ~= nil, "the chamber starts switched off")
local init_temp = assert(t.vessel_at(2, 2, "reflection_chamber")).temp_k
t.run_seconds(3.0)
local off_temp = assert(t.vessel_at(2, 2, "reflection_chamber")).temp_k
assert(
    off_temp <= init_temp + 0.8,
    "a switched-off chamber adds no reflector heat (init=" .. tostring(init_temp) .. ", off=" .. tostring(off_temp) .. ")"
)
toggle_chamber(p1)
t.run_seconds(2.0)
assert(assert(t.structure_at(2, 2)).state == "subcritical", "the tank-window switch engages the chamber")
assert(
    assert(t.vessel_at(2, 2, "reflection_chamber")).temp_k > off_temp + 0.5,
    "an engaged chamber heats its charge"
)
toggle_chamber(p1)
assert(assert(t.structure_at(2, 2)).state == "standby", "the switch disengages it")
local stopped_temp = assert(t.vessel_at(2, 2, "reflection_chamber")).temp_k
t.run_seconds(2.0)
assert(
    assert(t.vessel_at(2, 2, "reflection_chamber")).temp_k <= stopped_temp + 0.5,
    "a disengaged chamber stops adding heat"
)
local east_uf6 = (assert(conduit_matter.gas(3, 2, "l3"))["uf6"] or 0)
local east_k = assert(conduit_matter.temperature(3, 2, "l3"))
local west_uf6 = (assert(conduit_matter.gas(1, 2, "l3"))["uf6"] or 0)
local west_k = assert(conduit_matter.temperature(1, 2, "l3"))
assert(east_uf6 > 1.0, "east l3 receives uf6 (got " .. tostring(east_uf6) .. ")")
assert(east_k > 315.0, "east l3 warms from hot chamber discharge (got " .. tostring(east_k) .. ")")
assert(west_uf6 == 0, "west l3 receives no backflow (got " .. tostring(west_uf6) .. ")")
assert(west_k < 295.0, "west l3 stays at ambient inlet temperature (got " .. tostring(west_k) .. ")")
assert((assert(conduit_matter.gas(2, 1, "l3"))["uf6"] or 0) == 0, "north l3 receives no uf6")
assert((assert(conduit_matter.gas(2, 3, "l3"))["uf6"] or 0) == 0, "south l3 receives no uf6")
assert((assert(conduit_matter.gas(3, 2, "l2"))["uf6"] or 0) == 0, "east l2 receives no uf6")
assert((assert(conduit_matter.gas(3, 2, "l1"))["uf6"] or 0) == 0, "east l1 receives no uf6")

local ex_dir_normal = assert(t.examine(p1, 2, 2, chamber_target))
assert(
    table.concat(ex_dir_normal.lines, " "):find("west to east", 1, true) ~= nil,
    "default chamber flow examines as west to east"
)

-- Reversing flow through the tank window swaps inlet and outlet: the
-- remaining charge now relieves into the west pipe, never back into east.
local chamber_ui = assert(ui_controls.state(p1), "chamber window stays open")
assert(
    ui_controls.live_value(chamber_ui, "inverted") == false,
    "panel live inverted starts false"
)
ui_controls.script_action(p1, "reverse_flow")
t.run_ticks(2)
assert(
    ui_controls.live_value(assert(ui_controls.state(p1)), "inverted") == true,
    "reverse_flow flips panel live inverted to true"
)
local ex_dir_rev = assert(t.examine(p1, 2, 2, chamber_target))
assert(
    table.concat(ex_dir_rev.lines, " "):find("east to west", 1, true) ~= nil,
    "reversed chamber examines as east to west"
)
t.run_seconds(2.0)
local rev_west_uf6 = (assert(conduit_matter.gas(1, 2, "l3"))["uf6"] or 0)
assert(
    rev_west_uf6 > 1.0,
    "reversed chamber discharges uf6 into west l3 (got " .. tostring(rev_west_uf6) .. ")"
)

-- A multitool click toggles the same direction knob back to west -> east.
pick_up(p1, 2, 1, "multitool")
click_structure(p1, 2, 2, "reflection_chamber")
local ex_dir_restored = assert(t.examine(p1, 2, 2, chamber_target))
assert(
    table.concat(ex_dir_restored.lines, " "):find("west to east", 1, true) ~= nil,
    "multitool click restores west to east flow"
)

-- ---------------------------------------------------------------------------
-- 2. Nonlinear UF6 heating vs inert N2 & thermal state ladder
-- ---------------------------------------------------------------------------
local THERMAL_WORLD = [==[(
    name: "reflection chamber thermal ladder",
    blends: {
        "n2_inert": (
            rows: [("n2", 50.0)],
            temperature_k: 380.0,
            amount: total,
        ),
        "uf6_low": (
            rows: [("uf6:gas", 20.0)],
            temperature_k: 380.0,
            amount: total,
        ),
        "uf6_double": (
            rows: [("uf6:gas", 40.0)],
            temperature_k: 380.0,
            amount: total,
        ),
        "uf6_ladder": (
            rows: [("uf6:gas", 200.0)],
            temperature_k: 450.0,
            amount: total,
        ),
    },
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#.......#",
                "#########",
            ],
            structures: [
                (1, 2, "player_spawn"),
                (1, 1, "reflection_chamber", { "blend": "n2_inert" }),
                (3, 1, "reflection_chamber", { "blend": "uf6_low", "engaged": true }),
                (5, 1, "reflection_chamber", { "blend": "uf6_double", "engaged": true }),
                (7, 1, "reflection_chamber", { "blend": "uf6_ladder", "engaged": true }),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==]

t.world(THERMAL_WORLD, 0)
local p2 = t.join()
t.run_ticks(2)

assert(assert(t.structure_at(1, 1)).state == "standby", "inert N2 chamber stays on standby")
assert(assert(t.structure_at(1, 1)).sprite == "reflection_chamber", "standby sprite")
assert(not has_layer(p2, 1, 1, "pipe_intact_l3_8"), "unconnected west port omits west l3 pipe stub")
assert(not has_layer(p2, 1, 1, "pipe_intact_l3_4"), "unconnected east port omits east l3 pipe stub")
assert(not has_layer(p2, 1, 1, "reflection_chamber_flange_west"), "unconnected west port omits west flange cap")
assert(not has_layer(p2, 1, 1, "reflection_chamber_flange_east"), "unconnected east port omits east flange cap")
assert(assert(t.structure_at(7, 1)).state == "subcritical", "350 K UF6 chamber enters subcritical")
assert(has_layer(p2, 7, 1, "reflection_chamber_heat_1"), "subcritical lights one pip")

local ex_standby = assert(t.examine(p2, 1, 1, assert(t.target_at(p2, 1, 1, "reflection_chamber"))))
assert(table.concat(ex_standby.lines, " "):find("standby", 1, true) ~= nil, "examine reports standby")

t.run_seconds(2.0)
local inert_vessel = assert(t.vessel_at(1, 1, "reflection_chamber"))
assert(math.abs(inert_vessel.temp_k - 380.0) < 0.5, "inert N2 does not self-heat")
assert(assert(t.structure_at(1, 1)).state == "standby", "inert N2 stays on standby")

local dt_low = assert(t.vessel_at(3, 1, "reflection_chamber")).temp_k - 380.0
local dt_double = assert(t.vessel_at(5, 1, "reflection_chamber")).temp_k - 380.0
assert(dt_low > 30.0, "20 mol UF6 heats rapidly at 4x reflector power")
assert(dt_double > 1.5 * dt_low, "doubling UF6 moles delivers > 2x heating power (> 1.5x dT)")

local ladder_after_1 = assert(t.structure_at(7, 1))
local ladder_v1 = assert(t.vessel_at(7, 1, "reflection_chamber"))
assert(
    ladder_after_1.state == "critical",
    "200 mol UF6 reaches critical (>= 600 K), got "
        .. tostring(ladder_after_1.state)
        .. " at "
        .. tostring(ladder_v1.temp_k)
        .. " K"
)
assert(has_layer(p2, 7, 1, "reflection_chamber_heat_2"), "critical lights two pips")

t.run_seconds(3.0)
assert(assert(t.structure_at(7, 1)).state == "overheated", "200 mol UF6 reaches overheated (>= 1100 K)")
assert(has_layer(p2, 7, 1, "reflection_chamber_heat_3"), "overheated lights three pips")

t.run_seconds(4.5)
assert(assert(t.structure_at(7, 1)).state == "supercritical", "200 mol UF6 reaches supercritical (>= 1800 K)")
assert(has_layer(p2, 7, 1, "reflection_chamber_heat_4"), "supercritical lights four pips")

-- ---------------------------------------------------------------------------
-- 3. Frame assembly, panel gating & crowbar teardown
-- ---------------------------------------------------------------------------
local BUILD_WORLD = [==[(
    name: "reflection chamber construction",
    blends: {
        "uf6_active": (
            rows: [("uf6:gas", 20.0)],
            temperature_k: 380.0,
            amount: total,
        ),
    },
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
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
                (3, 1, "reflection_chamber", { "blend": "uf6_active", "engaged": true }),
                (1, 1, "machine_frame"),
            ],
            items: [
                (1, 2, "cable_coil"),
                (3, 2, "machine_board.reflection_chamber"),
                (1, 3, "metal"),
                (2, 3, "screwdriver"),
                (3, 3, "crowbar"),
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
)]==]

t.world(BUILD_WORLD, 0)
local p3 = t.join()
t.run_ticks(2)

pick_up(p3, 1, 2, "cable_coil")
click_structure(p3, 1, 1, "machine_frame")
t.run_seconds(2.5)
assert(assert(t.structure_at(1, 1)).state == "wired", "frame wired")
t.drop(p3)
t.run_ticks(2)

pick_up(p3, 3, 2, "machine_board.reflection_chamber")
click_structure(p3, 1, 1, "machine_frame")
assert(assert(t.structure_at(1, 1)).state == "boarded", "board installed")

pick_up(p3, 2, 2, "cable_coil")
click_structure(p3, 1, 1, "machine_frame")
t.drop(p3)
t.run_ticks(2)

pick_up(p3, 1, 3, "metal")
for _ = 1, 5 do
    click_structure(p3, 1, 1, "machine_frame")
end
t.drop(p3)
t.run_ticks(2)

pick_up(p3, 2, 3, "screwdriver")
click_structure(p3, 1, 1, "machine_frame")
t.run_seconds(4.5)
local built = assert(t.structure_at(1, 1))
assert(built.id == "reflection_chamber", "frame completes into reflection_chamber")
assert(built.state == "standby", "newly built chamber starts on standby")

click_structure(p3, 1, 1, "reflection_chamber")
assert(assert(t.structure_at(1, 1)).state == "open", "screwdriver opens standby panel")
assert(assert(t.structure_at(1, 1)).sprite == "reflection_chamber_open", "open panel sprite")

click_structure(p3, 1, 1, "reflection_chamber")
assert(assert(t.structure_at(1, 1)).state == "standby", "screwdriver closes panel back to standby")
assert(assert(t.structure_at(1, 1)).sprite == "reflection_chamber", "closed panel shows the housing again")

assert(assert(t.structure_at(3, 1)).state == "subcritical", "charged chamber is active")
click_structure(p3, 3, 1, "reflection_chamber")
assert(assert(t.structure_at(3, 1)).state == "subcritical", "screwdriver refuses to open active chamber")

click_structure(p3, 1, 1, "reflection_chamber")
assert(assert(t.structure_at(1, 1)).state == "open", "panel reopened for deconstruction")
t.drop(p3)
t.run_ticks(2)

pick_up(p3, 3, 3, "crowbar")
click_structure(p3, 1, 1, "reflection_chamber")
t.run_seconds(4.5)
assert(assert(t.structure_at(1, 1)).id == "machine_frame", "crowbar restores machine_frame")
assert(has_item(1, 1, "machine_board.reflection_chamber"), "crowbar yields reflection_chamber board")
assert(has_item(1, 1, "cable_coil"), "crowbar yields cable_coil")
assert(has_item(1, 1, "metal"), "crowbar yields metal")
-- Deconstructing a layer-3 PipeDevice must not overwrite non-fitting yield modes
-- (cable_coil stays on its default yellow line, so one cycle steps to blue).
t.drop(p3)
t.run_ticks(2)
pick_up(p3, 1, 1, "cable_coil")
local _ = t.messages(p3)
t.use_self(p3)
t.tick()
assert(
    table.concat(t.messages(p3), " "):find("the blue power line", 1, true) ~= nil,
    "deconstructing reflection_chamber preserves cable_coil default yellow mode"
)

-- ---------------------------------------------------------------------------
-- 4. Overpressure rupture (> 5000 kPa -> broken, dumps UF6 into room)
-- ---------------------------------------------------------------------------
local RUPTURE_WORLD = [==[(
    name: "reflection chamber rupture",
    blends: {
        "uf6_overpressure": (
            rows: [("uf6:gas", 800.0)],
            temperature_k: 2000.0,
            amount: total,
        ),
        "co2_tracer": (
            rows: [("co2", 120.0)],
            temperature_k: 300.0,
            amount: total,
        ),
    },
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            conduits: [
                (x: 3, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            structures: [
                (2, 1, "player_spawn"),
                (1, 2, "stationary_tank", { "blend": "co2_tracer" }),
                (2, 2, "manual_valve"),
                (4, 2, "reflection_chamber", { "blend": "uf6_overpressure", "engaged": true }),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]

t.world(RUPTURE_WORLD, 0)
local p_rupture = t.join()
t.tick()

assert(bit32.band(assert(t.conduit_joined(3, 2, "pipe", "l3")), 4) ~= 0, "west pipe joins chamber before rupture")
assert(bit32.band(assert(t.conduit_joined(5, 2, "pipe", "l3")), 8) ~= 0, "east pipe joins chamber before rupture")
assert((assert(t.room_gas(3, 2))["uf6"] or 0) == 0, "room initially holds no uf6")
t.run_seconds(10.0)
assert(assert(t.structure_at(4, 2)).state == "broken", "overpressured chamber ruptures into broken state")
assert(assert(t.structure_at(4, 2)).sprite == "reflection_chamber_broken", "broken sprite")
assert((assert(t.room_gas(3, 2))["uf6"] or 0) > 10.0, "ruptured chamber dumps uf6 into room")
assert(bit32.band(assert(t.conduit_joined(3, 2, "pipe", "l3")), 4) == 0, "west pipe detaches from ruptured chamber")
assert(t.conduit_joined(5, 2, "pipe", "l3") == 0, "east pipe detaches from ruptured chamber")

click_structure(p_rupture, 2, 2, "manual_valve")
t.run_seconds(3.0)
assert((assert(conduit_matter.gas(3, 2, "l3"))["co2"] or 0) > 5.0, "opened valve feeds co2 into west pipe")
assert((assert(conduit_matter.gas(5, 2, "l3"))["co2"] or 0) == 0, "ruptured chamber no longer bridges west pipe to east pipe")
assert(
    assert(t.vessel_at(4, 2, "reflection_chamber")).pressure_kpa == 0,
    "ruptured chamber shell does not refill from attached pipes"
)
local ex_broken = assert(t.examine(p_rupture, 4, 2, assert(t.target_at(p_rupture, 4, 2, "reflection_chamber"))))
local broken_text = table.concat(ex_broken.lines, " ")
assert(
    broken_text:find("west to east", 1, true) == nil and broken_text:find("east to west", 1, true) == nil,
    "ruptured chamber examine omits flow direction"
)
assert(
    broken_text:find("switched off", 1, true) == nil and broken_text:find("engaged", 1, true) == nil,
    "ruptured chamber examine omits reflector switch status"
)

-- ---------------------------------------------------------------------------
-- 5. One chamber: a thermal band is live condition, never a placed variant
-- ---------------------------------------------------------------------------
local PLACED_WORLD = [==[(
    name: "reflection chamber placed state",
    blends: {
        "n2_inert": (
            rows: [("n2", 50.0)],
            temperature_k: 380.0,
            amount: total,
        ),
        "uf6_hot": (
            rows: [("uf6:gas", 20.0)],
            temperature_k: 2000.0,
            amount: total,
        ),
    },
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#.......#",
                "#########",
            ],
            structures: [
                (1, 2, "player_spawn"),
                (1, 1, "reflection_chamber", "supercritical", { "blend": "n2_inert" }),
                (3, 1, "reflection_chamber", "standby", { "blend": "uf6_hot", "engaged": true, "inverted": true }),
                (5, 1, "reflection_chamber", "open", { "blend": "uf6_hot" }),
                (7, 1, "reflection_chamber", "destroyed"),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==]

t.world(PLACED_WORLD, 0)
local p5 = t.join()
t.run_ticks(2)

assert(assert(t.structure_at(1, 1)).state == "standby", "placed supercritical band syncs to inert standby")
assert(assert(t.structure_at(1, 1)).sprite == "reflection_chamber", "synced standby sprite")
assert(assert(t.structure_at(3, 1)).state == "supercritical", "placed standby syncs to its 2000 K charge")
assert(has_layer(p5, 3, 1, "reflection_chamber_heat_4"), "synced supercritical lights four pips")
assert(assert(t.structure_at(5, 1)).state == "open", "open panel is the operator's state and persists")
assert(assert(t.structure_at(7, 1)).state == "destroyed", "destroyed state persists")
assert(assert(t.structure_at(7, 1)).sprite == "reflection_chamber_destroyed", "destroyed sprite")

local ex_synced = assert(t.examine(p5, 3, 1, assert(t.target_at(p5, 3, 1, "reflection_chamber"))))
assert(table.concat(ex_synced.lines, " "):find("supercritical", 1, true) ~= nil, "examine reports live band")
assert(
    table.concat(ex_synced.lines, " "):find("east to west", 1, true) ~= nil,
    "placed inverted chamber examines as east to west"
)

-- ---------------------------------------------------------------------------
-- 6. An empty chamber mapped in a thermal band falls back to standby
-- ---------------------------------------------------------------------------
t.world([==[(
    name: "reflection chamber empty",
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#...#", "#...#", "#####"],
            structures: [
                (1, 1, "player_spawn"),
                (2, 2, "reflection_chamber", "subcritical"),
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
)]==], 0)
local p6 = t.join()
t.run_seconds(2.0)
assert(assert(t.structure_at(2, 2)).state == "standby", "an empty chamber does not retain a thermal band")
local ex_empty = assert(t.examine(p6, 2, 2, assert(t.target_at(p6, 2, 2, "reflection_chamber"))))
assert(
    table.concat(ex_empty.lines, " "):find("switched off", 1, true) ~= nil,
    "a mapped thermal band is not a switch grant"
)
assert(assert(t.structure_at(2, 2)).sprite == "reflection_chamber", "empty chamber standby sprite")

-- ---------------------------------------------------------------------------
-- 7. Closed-loop thermal siphon (zero external gas pumps)
-- ---------------------------------------------------------------------------
-- Cold leg (west) feeds dense UF6 into the engaged chamber by natural
-- convection; the chamber heats it and relieves hot UF6 into the east leg;
-- a temperature pump rejects heat into a secondary N2 sink; once cooled below
-- the temperature gate's threshold, cooled UF6 returns to the west leg.
local SIPHON_LOOP_WORLD = [==[(
    name: "reflection chamber thermal siphon loop",
    blends: {
        "uf6_loop_charge": (
            rows: [("uf6:gas", 250.0)],
            temperature_k: 380.0,
            amount: total,
        ),
        "n2_sink": (
            rows: [("n2", 4000.0)],
            temperature_k: 355.0,
            amount: total,
        ),
    },
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "###########",
                "#.........#",
                "#.........#",
                "#.........#",
                "#........g#",
                "###########",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 7, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (2, 4, "player_spawn"),
                (3, 4, "apn"),
                (3, 1, "reflection_chamber", { "blend": "uf6_loop_charge", "engaged": true }),
                (3, 3, "temperature_gate", "armed", { "dir": "west", "temperature": 480.0 }),
                (6, 2, "temperature_pump", "running", { "dir": "east", "ratio": 0.5 }),
                (8, 2, "stationary_tank", { "blend": "n2_sink" }),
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
    ],
)]==]

t.world(SIPHON_LOOP_WORLD, 0)
t.join()
t.run_seconds(10.0)
local sink_mid_k = assert(t.vessel_at(8, 2, "stationary_tank")).temp_k
t.run_seconds(10.0)

local chamber_siphon = assert(t.vessel_at(3, 1, "reflection_chamber"))
local sink_n2 = assert(t.vessel_at(8, 2, "stationary_tank"))
local cold_leg_k = assert(conduit_matter.temperature(2, 1, "l3"))
local hot_leg_k = assert(conduit_matter.temperature(4, 1, "l3"))
local cold_uf6 = (assert(conduit_matter.gas(2, 1, "l3"))["uf6"] or 0)
local hot_uf6 = (assert(conduit_matter.gas(4, 1, "l3"))["uf6"] or 0)

assert(
    cold_uf6 > 5.0 and hot_uf6 > 5.0,
    "closed siphon loop keeps UF6 circulating (cold=" .. tostring(cold_uf6) .. ", hot=" .. tostring(hot_uf6) .. ")"
)
-- `uf6`'s decay block emits 98.3% alpha / 1.7% prompt recoil heat rather than
-- 100% direct pipe `decay_heat`, leaving the hot leg ~9.8 K above the 480 K gate.
assert(
    chamber_siphon.temp_k > hot_leg_k + 50.0 and hot_leg_k > cold_leg_k + 5.0 and cold_leg_k < 480.0,
    "thermal siphon maintains chamber > hot leg > cold leg stratification (chamber="
        .. tostring(chamber_siphon.temp_k)
        .. ", hot="
        .. tostring(hot_leg_k)
        .. ", cold="
        .. tostring(cold_leg_k)
        .. ")"
)
assert(
    sink_n2.temp_k > 385.0 and sink_n2.temp_k > sink_mid_k + 10.0,
    "natural circulation continuously transports reactor heat into the N2 sink (mid="
        .. tostring(sink_mid_k)
        .. ", end="
        .. tostring(sink_n2.temp_k)
        .. ")"
)

-- ---------------------------------------------------------------------------
-- 8. Backed-up outlet traps hot gas and ruptures despite cool inlet supply
-- ---------------------------------------------------------------------------
local BACKED_UP_WORLD = [==[(
    name: "reflection chamber backed-up outlet",
    blends: {
        "uf6_supply": (
            rows: [("uf6:gas", 1600.0)],
            temperature_k: 450.0,
            amount: total,
        ),
    },
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            conduits: [
                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            structures: [
                (2, 1, "player_spawn"),
                (1, 2, "stationary_tank", { "blend": "uf6_supply" }),
                (3, 2, "reflection_chamber", { "engaged": true }),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]

t.world(BACKED_UP_WORLD, 0)
t.join()
t.run_seconds(75.0)

local backed_struct = assert(t.structure_at(3, 2))
local backed_vessel = assert(t.vessel_at(3, 2, "reflection_chamber"))
local supply_after = assert(t.vessel_at(1, 2, "stationary_tank"))
assert(
    backed_struct.state == "broken",
    "backed-up outlet traps cooking UF6 until the chamber ruptures (state="
        .. tostring(backed_struct.state)
        .. ", p="
        .. tostring(backed_vessel.pressure_kpa)
        .. ", t="
        .. tostring(backed_vessel.temp_k)
        .. ", supply_p="
        .. tostring(supply_after.pressure_kpa)
        .. ", supply_t="
        .. tostring(supply_after.temp_k)
        .. ")"
)
assert(
    (assert(t.room_gas(3, 2))["uf6"] or 0) > 10.0,
    "ruptured backed-up chamber dumps uf6 into the room"
)
assert(
    supply_after.temp_k < 475.0,
    "inlet supply receives no hot backflow from the cooking chamber (supply_t="
        .. tostring(supply_after.temp_k)
        .. ")"
)

-- ---------------------------------------------------------------------------
-- 9. Exchange-limit dials (stop_kpa intake limit, target_kpa release trigger)
--    and live Inlet / Chamber / Outlet readouts
-- ---------------------------------------------------------------------------
local DIALS_WORLD = [==[(
    name: "reflection chamber exchange limit dials",
    blends: {
        "cold_feed": (
            rows: [("uf6:gas", 900.0)],
            temperature_k: 360.0,
            amount: total,
        ),
    },
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            conduits: [
                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            structures: [
                (3, 1, "player_spawn"),
                (1, 2, "stationary_tank", { "blend": "cold_feed" }),
                (3, 2, "reflection_chamber", { "stop_kpa": 200.0, "target_kpa": 2500.0 }),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]

t.world(DIALS_WORLD, 0)
local p9 = t.join()
t.run_seconds(4.0)

-- stop_kpa = 200 caps dense intake near 200 kPa, and target_kpa = 2500 holds the
-- outlet relief valve shut so the empty east pipe stays at 0 mol UF6.
local held_capped = assert(t.vessel_at(3, 2, "reflection_chamber"))
assert(
    held_capped.pressure_kpa > 100.0 and held_capped.pressure_kpa < 260.0,
    "intake limit dial caps chamber pressure near 200 kPa (got " .. tostring(held_capped.pressure_kpa) .. ")"
)
assert(
    (assert(conduit_matter.gas(4, 2, "l3"))["uf6"] or 0) == 0,
    "outlet release trigger holds hot gas inside the chamber below 2500 kPa"
)

-- Open the panel and verify live inlet/chamber/outlet readouts + both dials.
click_structure(p9, 3, 2, "reflection_chamber")
local dial_ui = assert(ui_controls.state(p9), "reflection chamber tank panel opens")
assert(ui_controls.live_value(dial_ui, "stop_kpa") == 200.0, "panel streams stop_kpa")
assert(ui_controls.live_value(dial_ui, "target_kpa") == 2500.0, "panel streams target_kpa")
local in_kpa_live = ui_controls.number(ui_controls.live_value(dial_ui, "in_kpa"))
local out_kpa_live = ui_controls.number(ui_controls.live_value(dial_ui, "out_kpa"))
assert(in_kpa_live > 500.0, "panel streams live high-pressure west inlet line")
assert(out_kpa_live < 150.0, "panel streams live low-pressure east outlet line")
assert(ui_controls.find(p9, "/set/stop_kpa/value") ~= nil, "intake limit dial control renders")
assert(ui_controls.find(p9, "/set/target_kpa/value") ~= nil, "outlet release trigger dial control renders")

-- Raise intake limit via the panel dial -> chamber pressure climbs above 260 kPa.
ui_controls.set(p9, "stop_kpa", 1200)
t.run_seconds(1.5)
assert(
    ui_controls.live_value(assert(ui_controls.state(p9)), "stop_kpa") == 1200.0,
    "stop_kpa dial write updates live property"
)
assert(
    assert(t.vessel_at(3, 2, "reflection_chamber")).pressure_kpa > 400.0,
    "raising intake limit lets more cold gas convect into the chamber"
)
assert(
    (assert(conduit_matter.gas(4, 2, "l3"))["uf6"] or 0) == 0,
    "outlet stays shut while target_kpa remains at 2500 kPa"
)

-- Lower release trigger via the panel dial -> gas vents downhill into east pipe.
ui_controls.set(p9, "target_kpa", 100)
t.run_seconds(2.0)
assert(
    ui_controls.live_value(assert(ui_controls.state(p9)), "target_kpa") == 100.0,
    "target_kpa dial write updates live property"
)
assert(
    (assert(conduit_matter.gas(4, 2, "l3"))["uf6"] or 0) > 1.0,
    "lowering outlet release trigger vents gas into east pipe"
)
