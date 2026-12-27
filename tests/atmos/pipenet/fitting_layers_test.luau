local clock = require("@helpers/clock")
local composition = require("@helpers/composition")
local conduit_channels = require("@helpers/conduit_channels")
local conduit_matter = require("@helpers/conduit_matter")
local ui_controls = require("@helpers/ui_controls")

-- Loose atmos fittings cycle their piping layer with both Z (in hand) and
-- Shift+RMB (hovering on deck or in hand), wrench onto that chosen layer,
-- preserve that layer when unwrenched, and every layer-adjustable item
-- advertises Shift+RMB alongside Z.

local function has_shift_layer_hint(player: number, target: SpecObservedTarget): boolean
    for _, hint in t.action_hints(player, target) do
        if hint.id == "shift_set_layer" and hint.gesture == "shift_secondary" then
            return true
        end
    end
    return false
end

local function has_layer_control_hint(player: number, target: SpecObservedTarget): boolean
    for _, hint in t.action_hints(player, target) do
        if hint.id == "set_layer" or hint.id == "shift_set_layer" then
            return true
        end
    end
    return false
end

local function said(player: number, line: string): boolean
    for _, msg in t.messages(player) do
        if msg == line then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- 1. Loose temperature_pump & connector_port fittings: Z & Shift+RMB cycling,
--    non-L3 wrenching, stub auto-aim on non-L3, and layer preserved on unwrench
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "loose fitting layer roundtrip",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [(3, 2, "player_spawn")],
            items: [
                (3, 2, "wrench"),
                (2, 2, "temperature_pump_fitting"),
                (4, 2, "connector_port_fitting"),
            ],
            conduits: [
                // Layer-2 pipes east/west of (2,2) and south of (4,2); layer-3 pipe at (2,2) and north of (4,2).
                (x: 1, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 3, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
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
    7
)

local p = t.join()
t.tick()

-- Cycle temperature_pump_fitting on the floor via Shift+RMB from default L3 -> L4 -> L5 -> L1 -> L2.
local tpump_fit = assert(t.target_at(p, 2, 2, "temperature_pump_fitting"))
assert(has_shift_layer_hint(p, tpump_fit), "temperature_pump_fitting offers Shift+RMB Select layer")
local _ = t.messages(p)
for _ = 1, 4 do
    t.use_item(p, tpump_fit, "shift_secondary")
end
t.tick()
assert(said(p, "Pipe layer set to 2."), "Shift+RMB cycles temperature_pump_fitting to layer 2")

-- Pick up connector_port_fitting and cycle via Z (in hand) from L3 -> L4 -> L5 -> L1 -> L2.
local port_fit = assert(t.target_at(p, 4, 2, "connector_port_fitting"))
assert(has_shift_layer_hint(p, port_fit), "connector_port_fitting offers Shift+RMB Select layer")
t.click(p, 4, 2, port_fit)
t.run_ticks(2)
assert(t.hands(p).held == "connector_port_fitting", "connector_port_fitting picked up")
local _ = t.messages(p)
for _ = 1, 4 do
    t.use_self(p)
end
t.tick()
assert(said(p, "Pipe layer set to 2."), "Z cycles held connector_port_fitting to layer 2")
t.drop(p)
t.run_ticks(2)

-- Wrench temperature_pump_fitting onto (2,2) over the existing L3 pipe -> stands on L2!
t.click(p, 3, 2, assert(t.target_at(p, 3, 2, "wrench")))
t.run_ticks(2)
t.click(p, 2, 2, assert(t.target_at(p, 2, 2, "temperature_pump_fitting")))
t.run_seconds(2.5)
local tpump = assert(t.structure_at(2, 2))
assert(tpump.id == "temperature_pump", "layer-2 temperature pump fastens over a layer-3 run")
assert(conduit_channels.at(2, 2, "pipe") == "l3", "layer-3 run underneath remains untouched")
assert(bit32.band(assert(t.conduit_joined(1, 2, "pipe", "l2")), 4) ~= 0, "west l2 pipe joins l2 temperature pump")
assert(bit32.band(assert(t.conduit_joined(3, 2, "pipe", "l2")), 8) ~= 0, "east l2 pipe joins l2 temperature pump")

-- Unwrenching preserves layer 2 on the returned fitting: re-wrenching immediately succeeds on L2!
t.click(p, 2, 2, assert(t.target_at(p, 2, 2, "temperature_pump")))
t.run_seconds(2.5)
assert(t.structure_at(2, 2) == nil, "temperature pump unwrenched")
local returned_tpump = assert(t.target_at(p, 2, 2, "temperature_pump_fitting"))
t.click(p, 2, 2, returned_tpump)
t.run_seconds(2.5)
assert(
    assert(t.structure_at(2, 2)).id == "temperature_pump",
    "unwrenched temperature_pump_fitting preserved layer 2 across roundtrip"
)

-- Move connector_port_fitting to (4,2) and wrench it down: auto-aim picks south (l2), not north (l3)!
t.drop(p)
t.run_ticks(2)
t.click(p, 3, 2, assert(t.target_at(p, 3, 2, "connector_port_fitting")))
t.run_ticks(2)
t.move(p, "east")
t.run_ticks(5)
t.drop(p)
t.run_ticks(2)
t.move(p, "west")
t.run_ticks(5)
t.click(p, 3, 2, assert(t.target_at(p, 3, 2, "wrench")))
t.run_ticks(2)
t.click(p, 4, 2, assert(t.target_at(p, 4, 2, "connector_port_fitting")))
t.run_seconds(2.5)
local port = assert(t.structure_at(4, 2))
assert(port.id == "connector_port", "connector_port built on layer 2")
assert(port.sprite == "connector_port_s", "layer-2 connector_port auto-aimed toward south l2 run, not north l3")
assert(bit32.band(assert(t.conduit_joined(4, 3, "pipe", "l2")), 1) ~= 0, "south l2 pipe joined l2 connector_port")
assert(t.conduit_joined(4, 1, "pipe", "l3") == 0, "north l3 pipe stayed unjoined")

-- Unwrenching connector_port preserves layer 2 on the returned fitting.
t.click(p, 4, 2, assert(t.target_at(p, 4, 2, "connector_port")))
t.run_seconds(2.5)
t.click(p, 4, 2, assert(t.target_at(p, 4, 2, "connector_port_fitting")))
t.run_seconds(2.5)
assert(
    assert(t.structure_at(4, 2)).sprite == "connector_port_s",
    "unwrenched connector_port_fitting preserved layer 2 and south facing"
)
assert(bit32.band(assert(t.conduit_joined(4, 3, "pipe", "l2")), 1) ~= 0, "re-wrenched port rejoins l2")

-- ---------------------------------------------------------------------------
-- 2. Scupper fitting: Shift+RMB layer cycling, wall-mount build on non-L3,
--    and layer preserved on unwrench
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "scupper layer roundtrip",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [(2, 1, "player_spawn")],
            items: [(2, 1, "scupper_fitting"), (1, 1, "wrench")],
            conduits: [
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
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
    7
)

local ps = t.join()
t.tick()
local scupper_fit = assert(t.target_at(ps, 2, 1, "scupper_fitting"))
assert(has_shift_layer_hint(ps, scupper_fit), "scupper_fitting offers Shift+RMB Select layer")
local _ = t.messages(ps)
for _ = 1, 4 do
    t.use_item(ps, scupper_fit, "shift_secondary")
end
t.tick()
assert(said(ps, "Pipe layer set to 2."), "Shift+RMB cycles scupper_fitting to layer 2")

t.click(ps, 2, 1, scupper_fit)
t.run_ticks(2)
ui_controls.build(ps, "scupper_fitting", "scupper", 2, 0)
t.run_seconds(2.5)
local scupper = assert(t.structure_at(2, 1))
assert(scupper.id == "scupper", "layer-2 scupper mounts over an existing layer-3 run")
assert(bit32.band(assert(t.conduit_joined(2, 2, "pipe", "l2")), 1) ~= 0, "south l2 run joins layer-2 scupper")

-- Unwrenching scupper preserves layer 2 onto the yielded scupper_fitting.
t.click(ps, 1, 1, assert(t.target_at(ps, 1, 1, "wrench")))
t.run_ticks(2)
t.click(ps, 2, 1, assert(t.target_at(ps, 2, 1, "scupper")))
t.run_seconds(2.5)
assert(t.structure_at(2, 1) == nil, "scupper unwrenched")
t.drop(ps)
t.run_ticks(2)
t.click(ps, 2, 1, assert(t.target_at(ps, 2, 1, "scupper_fitting")))
t.run_ticks(2)
ui_controls.build(ps, "scupper_fitting", "scupper", 2, 0)
t.run_seconds(2.5)
assert(
    assert(t.structure_at(2, 1)).id == "scupper",
    "unwrenched scupper_fitting kept layer 2 and rebuilt over the layer-3 pipe"
)

-- ---------------------------------------------------------------------------
-- 3. Shift+RMB hover option on the 4 remaining layer-controlled items;
--    the shared vertical fittings have no layer selector
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "shift secondary on all layer items",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [(3, 2, "player_spawn")],
            items: [
                (2, 1, "pipe"),
                (3, 1, "deck_spine"),
                (4, 1, "radiator_pipe"),
                (2, 2, "pipe_meter"),
                (3, 2, "deck_hatch"),
                (4, 2, "cable_coil"),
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
    7
)

local pi = t.join()
t.tick()

local CASES: { { x: number, y: number, id: string, msg: string } } = {
    { x = 2, y = 1, id = "pipe", msg = "Pipe layer set to 4." },
    { x = 4, y = 1, id = "radiator_pipe", msg = "Pipe layer set to 4." },
    { x = 2, y = 2, id = "pipe_meter", msg = "Meter layer set to 4. Drop it before fastening." },
    { x = 4, y = 2, id = "cable_coil", msg = "You set the coil to the blue power line." },
}

for _, case in CASES do
    local target = assert(t.target_at(pi, case.x, case.y, case.id), "expected " .. case.id)
    assert(has_shift_layer_hint(pi, target), case.id .. " advertises Shift+RMB Select layer")
    local _ = t.messages(pi)
    t.use_item(pi, target, "shift_secondary")
    t.tick()
    assert(said(pi, case.msg), case.id .. " cycles layer on Shift+RMB (expected: " .. case.msg .. ")")
end

for _, case in {
    { x = 3, y = 1, id = "deck_spine" },
    { x = 3, y = 2, id = "deck_hatch" },
} do
    local target = assert(t.target_at(pi, case.x, case.y, case.id), "expected " .. case.id)
    assert(not has_layer_control_hint(pi, target), case.id .. " has no layer selector")
end

-- ---------------------------------------------------------------------------
-- 4. Multi-layer temperature pumps on one tile: RPD & wrench stacking across
--    distinct layers, same-layer refusal, covered-tile body seat offsets, and
--    independent thermal operation per layer
-- ---------------------------------------------------------------------------
local function rpd_dial_spec(player: number, key: string): ui_controls.Record
    local data = ui_controls.record(ui_controls.state(player).data)
    for _, dial in ui_controls.rows(data.dials) do
        if dial.key == key then
            return dial
        end
    end
    error("no dial named " .. key)
end

local function rpd_pick(player: number, key: string, label: string): string
    for _, opt in ui_controls.rows(rpd_dial_spec(player, key).options) do
        if opt.label == label then
            return ui_controls.text(opt.value)
        end
    end
    error("no " .. key .. " button labeled " .. label)
end

local function rpd_set(player: number, key: string, label: string): ()
    ui_controls.press(player, "/dial/" .. key .. "/" .. rpd_pick(player, key, label))
    t.tick()
end

local function rpd_work(): ()
    t.run_ticks(clock.deadline_ticks(0.4) + 4)
end

t.world(
    [==[(
    name: "multi-layer temperature pumps",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        'f': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#########",
                "#..f....#",
                "#......g#",
                "#.......#",
                "#########",
            ],
            structures: [
                (3, 2, "player_spawn"),
                (1, 2, "apn"),
            ],
            items: [
                (2, 2, "rpd"),
                (4, 2, "wrench"),
                (2, 3, "temperature_pump_fitting"),
                (4, 3, "temperature_pump_fitting"),
                (4, 1, "temperature_pump_fitting"),
            ],
            conduits: [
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
                // Layer 2 & layer 4 runs across covered tile (3, 1) (RPD stacking + thermal test).
                (x: 1, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 2, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                // Layer 2 & layer 4 runs across exposed tile (3, 3) (loose fitting + wrench test).
                (x: 2, y: 3, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 4, y: 3, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 2, y: 3, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 4, y: 3, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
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
    7
)

local m = t.join()
t.tick()

-- Pick up the RPD and place a layer-2 temperature pump on covered tile (3, 1).
t.click(m, 2, 2, assert(t.target_at(m, 2, 2, "rpd")))
t.run_ticks(2)
t.use_self(m)
t.tick()
rpd_set(m, "recipe", "Temperature Pump")
rpd_set(m, "layer", "2")
composition.click_deck(m, 3, 1)
rpd_work()

local pump_l2 = assert(t.target_at(m, 3, 1, "temperature_pump"), "layer-2 pump built via RPD")
assert(bit32.band(assert(t.conduit_joined(2, 1, "pipe", "l2")), 4) ~= 0, "west l2 pipe joins l2 pump")
assert(bit32.band(assert(t.conduit_joined(4, 1, "pipe", "l2")), 8) ~= 0, "east l2 pipe joins l2 pump")
assert(
    bit32.band(assert(t.conduit_joined(2, 1, "pipe", "l4")), 4) == 0,
    "west l4 pipe stays unjoined eastward before l4 pump is placed"
)

-- Dial layer 4, close the RPD window, verify hover hints over the existing pump
-- advertise Build rather than View interface, and click the standing pump directly.
rpd_set(m, "layer", "4")
t.ui_close(m)
t.tick()

local has_rpd_build_hint = false
local has_panel_hint = false
for _, hint in t.action_hints(m, pump_l2) do
    if hint.id == "build_on_inline_device" and hint.gesture == "primary" then
        has_rpd_build_hint = true
    end
    if hint.id == "view_interface" then
        has_panel_hint = true
    end
end
assert(has_rpd_build_hint, "holding RPD over a temperature pump advertises Build")
assert(not has_panel_hint, "holding RPD over a temperature pump hides View interface")

t.click(m, 3, 1, pump_l2)
t.tick()
assert(t.ui(m) == nil, "clicking an existing temperature pump with RPD does not open its panel")
rpd_work()

local pump_l4 = assert(t.target_at(m, 3, 1, "temperature_pump"), "layer-4 pump built via RPD")
assert(not t.same_target(pump_l2, pump_l4), "layer-4 pump coexists with layer-2 pump on one tile")
assert(t.target_at(m, 3, 1, pump_l2) ~= nil, "layer-2 pump remains independently targetable")
assert(bit32.band(assert(t.conduit_joined(2, 1, "pipe", "l4")), 4) ~= 0, "west l4 pipe joins l4 pump")
assert(bit32.band(assert(t.conduit_joined(4, 1, "pipe", "l4")), 8) ~= 0, "east l4 pipe joins l4 pump")

-- Covered tiles keep distinct non-zero channel seat offsets for stacked inline devices.
local off_l2 = t.seen(m, pump_l2).offset
local off_l4 = t.seen(m, pump_l4).offset
assert(
    (off_l2.x ~= 0 or off_l2.y ~= 0) and (off_l4.x ~= 0 or off_l4.y ~= 0),
    "stacked covered-tile temperature pumps keep non-zero channel seats"
)
assert(
    off_l2.x ~= off_l4.x or off_l2.y ~= off_l4.y,
    "layer-2 and layer-4 pumps seat at distinct pixel offsets on a covered floor"
)

-- Duplicate on an already-occupied layer (layer 2) is refused.
t.use_self(m)
t.tick()
rpd_set(m, "layer", "2")
t.ui_close(m)
t.tick()
local _ = t.messages(m)
t.click(m, 3, 1, pump_l2)
rpd_work()
assert(said(m, "Something is already under the floor here."), "duplicate layer-2 RPD build refused")

-- Operate each stacked pump independently on its own layer.
t.drop(m)
t.run_ticks(2)
assert(conduit_matter.heat(1, 1, 40000.0, "l2"), "heated l2 inlet")
assert(conduit_matter.heat(1, 1, 40000.0, "l4"), "heated l4 inlet")
t.tick()
local l2_out_0 = assert(conduit_matter.temperature(5, 1, "l2"))
local l4_out_0 = assert(conduit_matter.temperature(5, 1, "l4"))

t.click(m, 3, 1, pump_l2)
t.tick()
ui_controls.toggle(m, "on")
t.tick()
ui_controls.set(m, "ratio", 1)
t.ui_close(m)
t.run_seconds(25)
local l2_out_1 = assert(conduit_matter.temperature(5, 1, "l2"))
local l4_out_1 = assert(conduit_matter.temperature(5, 1, "l4"))
assert(l2_out_1 > l2_out_0 + 5.0, "layer-2 pump heats its own layer-2 outlet")
assert(math.abs(l4_out_1 - l4_out_0) < 0.5, "layer-4 outlet stays unchanged while layer-4 pump is off")

t.click(m, 3, 1, pump_l4)
t.tick()
ui_controls.toggle(m, "on")
t.tick()
ui_controls.set(m, "ratio", 1)
t.ui_close(m)
t.run_seconds(25)
local l4_out_2 = assert(conduit_matter.temperature(5, 1, "l4"))
assert(l4_out_2 > l4_out_0 + 5.0, "layer-4 pump independently heats its own layer-4 outlet")

-- Loose fitting + wrench stacking on (3, 3): two layers coexist, same layer refuses.
t.click(m, 4, 2, assert(t.target_at(m, 4, 2, "wrench")))
t.run_ticks(2)
t.swap_hands(m)
t.tick()

local function wrench_fitting_at_3_3(fx: number, fy: number, cycles: number): ()
    t.click(m, fx, fy, assert(t.target_at(m, fx, fy, "temperature_pump_fitting")))
    t.run_ticks(2)
    for _ = 1, cycles do
        t.use_self(m)
        t.tick()
    end
    t.move(m, "south")
    t.run_ticks(5)
    t.drop(m)
    t.run_ticks(2)
    t.move(m, "north")
    t.run_ticks(5)
    t.swap_hands(m)
    t.tick()
    t.click(m, 3, 3, assert(t.target_at(m, 3, 3, "temperature_pump_fitting")))
    t.run_seconds(2.5)
    t.swap_hands(m)
    t.tick()
end

wrench_fitting_at_3_3(2, 3, 4) -- L3 -> L2
local wrench_l2 = assert(t.target_at(m, 3, 3, "temperature_pump"), "layer-2 pump wrenched onto (3, 3)")
assert(bit32.band(assert(t.conduit_joined(2, 3, "pipe", "l2")), 4) ~= 0, "west l2 pipe joins wrenched l2 pump")
assert(bit32.band(assert(t.conduit_joined(4, 3, "pipe", "l2")), 8) ~= 0, "east l2 pipe joins wrenched l2 pump")

wrench_fitting_at_3_3(4, 3, 1) -- L3 -> L4
local wrench_l4 = assert(t.target_at(m, 3, 3, "temperature_pump"), "layer-4 pump wrenched onto (3, 3)")
assert(not t.same_target(wrench_l2, wrench_l4), "two wrenched temperature pumps coexist across layers")
assert(bit32.band(assert(t.conduit_joined(2, 3, "pipe", "l4")), 4) ~= 0, "west l4 pipe joins wrenched l4 pump")
assert(bit32.band(assert(t.conduit_joined(4, 3, "pipe", "l4")), 8) ~= 0, "east l4 pipe joins wrenched l4 pump")

local _ = t.messages(m)
wrench_fitting_at_3_3(4, 1, 4) -- duplicate L2
assert(said(m, "Something is already under the floor here."), "duplicate layer-2 wrench build refused")
assert(t.target_at(m, 3, 3, "temperature_pump_fitting") ~= nil, "refused loose fitting stays on the tile")
