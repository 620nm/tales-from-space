local conduit_channels = require("@helpers/conduit_channels")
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
-- 3. Shift+RMB hover option on all 5 existing Z-cycled layer items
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
                (3, 1, "pipe_adapter"),
                (4, 1, "radiator_pipe"),
                (2, 2, "pipe_meter"),
                (4, 2, "cable_coil"),
            ],
        ),
    ],
)]==],
    7
)

local pi = t.join()
t.tick()

local CASES: { { x: number, y: number, id: string, msg: string } } = {
    { x = 2, y = 1, id = "pipe", msg = "Pipe layer set to 4." },
    { x = 3, y = 1, id = "pipe_adapter", msg = "Pipe layer set to 4." },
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
