-- The two panels the grid wears, from the other side of the glass.
--
-- An APN and a power storage unit both draw `ui/documents/power.ts` over
-- declared native power properties (`content/lib/power/power_panel.luau`):
-- battery readings, channels/throttles, and one block per wired cable
-- layer under the machine. The APN also composes its native `link` module and
-- nothing else: its files are a laptop's.
local power_window = require("@helpers/power_window")
local ui_controls = require("@helpers/ui_controls")

t.world(
    [==[(
    name: "power windows",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'S': (composition: (components: [(component: "station_base")])),
        'a': (composition: (components: [(component: "station_base")])),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
        'l': (composition: (components: [(component: "station_base")]), fixture: Some(Light)),
    },
    levels: [
        (
            rows: [
                "########",
                "#G..S..#",
                "#a...ol#",
                "########",
            ],
            structures: [(2, 2, "player_spawn"), (4, 1, "smes"), (1, 2, "apn")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            labels: [(1, 2, "Engineering")],
        ),
    ],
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
t.run_seconds(3) -- the electrical pass is 0.5 Hz; let one land

local function walk(dir: "east")
    t.move(p, dir)
    t.run_ticks(5)
end

-- ---------------------------------------------------------------
-- THE AREA PANEL. Battery readings, class channels, wired ports, and the
-- native link module.
-- ---------------------------------------------------------------
t.click(p, 1, 2, assert(t.target_at(p, 1, 2)))
t.tick()
local apc = ui_controls.state(p)
assert(apc, "clicking the panel opens its window")
assert(apc.document == "modules", "APN composes its native link beside its power view")
assert(
    apc.stores == nil and apc.program_slots == nil and apc.editor == nil,
    "and shows a bare hand no file and no program"
)

assert(power_window.value(p, "store.capacity_j") == 1000000, "tg's 1 MJ cell")
assert(power_window.value(p, "store.level") > 0.0, "and the level reads it")

local gate_rows = power_window.value(p, "gates.delivering") :: { { class: string, delivering: boolean } }
local seen_classes: { [string]: boolean } = {}
for _, row in ipairs(gate_rows) do
    seen_classes[row.class] = row.delivering
end
for _, class in ipairs({ "equipment", "lighting", "environment" }) do
    assert(seen_classes[class] == true, class .. " is delivering on a fed panel")
end
assert(assert(t.structure_at(1, 2)).fields["lunatic/tfs:power_alarm"] == nil, "and calls no alarm")
assert(power_window.live(p).input_limit_w == nil, "an APN has no dial: the ladder is the pack's")

local function delivering(class: string): boolean
    return assert(assert(t.store_at(1, 2)).delivering)[class] == true
end
local TUBE = assert(t.light_at(6, 2)).color
assert(power_window.value(p, "gates.master") == true, "the main breaker ships closed")
power_window.toggle(p, "gates_master")
t.run_seconds(3)
assert(assert(t.store_at(1, 2)).master == false, "the breaker opened")
assert(power_window.value(p, "gates.master") == false, "and the panel says so")
assert(not delivering("lighting"), "a panel with its breaker open feeds nothing")
local lamp = assert(t.light_at(6, 2))
assert(lamp.color == "#C87A28", "so its room drops to the fittings' own amber cells on a full panel")
assert(t.ledger_has("DeliveryGateSet"), "throwing it is on the record")
power_window.toggle(p, "gates_master")
t.run_seconds(3)
lamp = assert(t.light_at(6, 2))
assert(assert(t.store_at(1, 2)).master == true, "the breaker closed")
assert(lamp.lit and lamp.color == TUBE, "and closing it brings the room back: " .. lamp.color)

-- Both throws are the master's -- a row naming no class -- attributed to
-- the script triggered by the crewman who pressed the panel.
local presser_id = (
    assert(t.ledger_rows("lunatic/tfs:joined_job")[1], "the join is on the record").fields :: {
        [string]: unknown,
    }
).body
assert(type(presser_id) == "number", "the join row names the crewman")
local thrown = t.ledger_rows("DeliveryGateSet")
assert(#thrown == 2, "two throws, open then closed: " .. #thrown)
for index, row in ipairs(thrown) do
    assert(row.class == nil, "throw " .. index .. " is the master: " .. tostring(row.class))
    assert(row.on == (index == 2), "throw " .. index .. " opened, then closed")
    local by = row.actor
    assert(
        by.kind == "script" and by.triggered_by == presser_id,
        "throw " .. index .. " is triggered by the presser: " .. by.kind
    )
end

local l1 = assert(power_window.port(p, "l1"), "L1 is wired under the APN")
local l2 = assert(power_window.port(p, "l2"), "L2 is wired under the APN")
assert(l1.mode == "output", "L1 feeds the room")
assert(l2.mode == "input", "L2 is where it takes from")
assert(power_window.port(p, "l3") == nil, "and there is no blue main under it")
assert(l1.out_w >= 0, "a port reports its wattage")

-- Turning a wired port round lands on the record and updates the panel.
power_window.port_mode(p, "l1", "bidirectional")
assert(
    assert(assert(t.ports_at(1, 2, "power")).channels["l1"]).mode == "bidirectional",
    "the port turned round"
)
assert(assert(power_window.port(p, "l1")).mode == "bidirectional", "and the panel says so")
assert(t.ledger_has("MachineToggled"), "turning a port is on the record")
power_window.port_mode(p, "l1", "output")
t.run_seconds(3)
assert(t.lit(6, 2), "the room circuit is feeding its lamp again")

-- Reserve toggle on a wired port flips cleanly and records MachineToggled.
assert(assert(power_window.port(p, "l1")).reserve == false, "L1 reserve starts off")
power_window.port_reserve(p, "l1")
assert(assert(power_window.port(p, "l1")).reserve == true, "L1 reserve toggled on")
power_window.port_reserve(p, "l1")
assert(assert(power_window.port(p, "l1")).reserve == false, "L1 reserve toggled back off")

-- Malformed, non-canonical, unwired, and non-finite client payloads resolve to
-- nil against the unfiltered property snapshot (zero faults, zero refusals).
local power_panel = t.content_module("power/power_panel") :: any
local sample_now = {
    ["ports.0.0.mode"] = { value = "output" },
    ["ports.0.0.reserve"] = { value = false },
    output_limit_w = { value = 200000, min = 0, max = 200000 },
}
local apc_cfg = { gates = true }
local smes_cfg = { throttles = true }
for _, bad in ipairs({ "9.9", "00.0", "0.2", "bad" }) do
    assert(power_panel.resolve_act(apc_cfg, "port_reserve", bad, sample_now) == nil, `forged reserve {bad} ignored`)
end
for _, bad in ipairs({ "9.9:input", "00.0:input", "0.2:input", "0.0:sideways" }) do
    assert(power_panel.resolve_act(apc_cfg, "port_mode", bad, sample_now) == nil, `forged mode {bad} ignored`)
end
for _, bad in ipairs({ "nan", "inf", "-inf", "1e400", "abc" }) do
    assert(power_panel.resolve_act(smes_cfg, "output_limit_w", bad, sample_now) == nil, `non-finite limit {bad} ignored`)
end
local good_reserve = assert(power_panel.resolve_act(apc_cfg, "port_reserve", "0.0", sample_now))
assert(good_reserve["ports.0.0.reserve"] == true, "canonical wired reserve flips")
local good_mode = assert(power_panel.resolve_act(apc_cfg, "port_mode", "0.0:bidirectional", sample_now))
assert(good_mode["ports.0.0.mode"] == "bidirectional", "canonical wired mode writes")

-- Load-class toggles and unwired port controls are never offered on the panel.
assert(ui_controls.find(p, "/gates/equipment/toggle") == nil, "unoffered class switch is absent")
assert(ui_controls.find(p, "/port/0/2/mode/input") == nil, "unwired layer 3 is absent")
assert(ui_controls.find(p, "/port/0/0/mode/sideways") == nil, "invalid mode is absent")
assert(delivering("equipment") and delivering("lighting"), "offered classes remain live")
assert(assert(t.ports_at(1, 2, "power")).channels["l3"] == nil, "no third port exists")

-- ---------------------------------------------------------------
-- THE BANK. Pure script power panel: store, two breakers, two throttles,
-- and ONE wired port (l2).
-- ---------------------------------------------------------------
walk("east")
walk("east")
t.click(p, 4, 1, assert(t.target_at(p, 4, 1)))
t.tick()
local smes = ui_controls.state(p)
assert(smes, "clicking the bank opens its window")
assert(smes.document == "script", "the bank opens a script power document")
assert(power_window.value(p, "store.capacity_j") == 5000000, "five standard cells")
assert(power_window.value(p, "input_on") == true, "both breakers closed out of the box")
assert(power_window.value(p, "output_on") == true)
assert(power_window.row(p, "input_limit_w").max == 200000.0, "tg's 200 kW rate")
assert(power_window.value(p, "output_limit_w") == 200000.0, "and both dials wide open")
assert(assert(power_window.port(p, "l2")).mode == "input", "it takes from the backbone")
assert(power_window.port(p, "l1") == nil, "and stands on no other line")

-- Each input action reads its own property and leaves the output alone.
power_window.toggle(p, "input_on")
assert(power_window.value(p, "input_on") == false and power_window.value(p, "output_on") == true)
power_window.set(p, "input_limit_w", 50000)
assert(power_window.value(p, "input_limit_w") == 50000 and power_window.value(p, "output_limit_w") == 200000)

-- Dials validate against the live store cap: valid writes land; over-cap is
-- refused as out_of_range and moves nothing.
power_window.set(p, "output_limit_w", 0)
assert(power_window.value(p, "output_limit_w") == 0.0, "the throttle went to nothing")
power_window.set(p, "output_limit_w", 200000)
assert(power_window.value(p, "output_limit_w") == 200000.0, "and back to the unit's rate")
local refused_before = #t.ledger_rows("ScriptEffectRefused")
power_window.set(p, "output_limit_w", 1e+30)
assert(power_window.value(p, "output_limit_w") == 200000.0, "past the cap nothing moves")
local refused_after = t.ledger_rows("ScriptEffectRefused")
assert(
    #refused_after == refused_before + 1 and refused_after[#refused_after].why == "out_of_range",
    "an out-of-range throttle write is refused on the record"
)
power_window.toggle(p, "output_on")
assert(power_window.value(p, "output_on") == false, "the breaker opened")
assert(#t.script_errors() == 0, "power panel interactions raised no script errors")
