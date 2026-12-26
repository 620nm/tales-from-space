local ui_controls = require("@helpers/ui_controls")

-- The turbine console's window (tg turbine_computer.dm:50-119): the
-- console and the core rotor are endpoints on the room panel's hub. At
-- round start a console auto-links the first working turbine on its own
-- hub (while a console on a hub with no turbine stays unlinked), opening
-- it reads the rotor over the wire, and its power switch and intake valve
-- drive it the same way (lib/power/turbine_console.luau over
-- lib/power/turbine_service.luau).

local CHANNEL = "turbine"

-- A powered room: the generator feeds the APN, whose socket at (3, 2)
-- cords the console and the rotor (docs/POWER.md, "Outlets and cords").
-- The panel is also the hub both endpoints are joined to.
t.world(
    [==[(
    name: "turbine control room",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base")])),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "########",
                "#G.....#",
                "#a.o...#",
                "#......#",
                "#o.....#",
                "########",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (4, 4, "player_spawn", { "jobs": "assistant" }),
                (5, 3, "player_spawn", { "jobs": "medic" }),
                (1, 2, "apn", { "device_link_1": "network_card" }),
                (4, 1, "access_point", { "device_link_1": "network_card", "access": "station.medical", "mount": "north" }),
                (2, 3, "steam_inlet", "closed", { "dir": "east" }),
                (3, 3, "steam_core", "closed", { "dir": "east" }),
                (4, 3, "steam_exhaust", "closed", { "dir": "east" }),
            ],
            labels: [(4, 1, "Medical AP")],
            machines: [
                (3, 4, "turbine_computer"),
                (5, 4, "turbine_computer"),
            ],
            links: [(1, 2, 3, 3), (1, 2, 5, 4), (4, 1, 3, 4)],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
        "........",
        "........",
    ],
)]==],
    0
)

local p = t.join("assistant")
local q = t.join("medic")
t.tick()

local function script_data(reader: number?): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(reader or p, CHANNEL), "the console's window is open"))
    return ui_controls.record(panel.data)
end

local function hub_row(data: ui_controls.Record, name: string): ui_controls.Record
    local network = ui_controls.record(data.network)
    for _, hub in ui_controls.rows(network.hubs) do
        if hub.name == name then
            return hub
        end
    end
    error("expected nearby hub: " .. name)
end

local function check_hub_access(): ()
    local assistant_hub = hub_row(script_data(p), "Medical AP")
    local medic_hub = hub_row(script_data(q), "Medical AP")
    assert(
        assistant_hub.available == false and assistant_hub.refusal == "access_denied",
        "the assistant keeps the medical access point denied"
    )
    assert(
        medic_hub.available == true and medic_hub.refusal == nil,
        "the medic keeps its medical access point available"
    )
    assert(assistant_hub.mac == medic_hub.mac, "each reader gets its own verdict for the same hub")
end

local function same_history(left: ui_controls.Record, right: ui_controls.Record): boolean
    local left_rows = ui_controls.rows(left.history)
    local right_rows = ui_controls.rows(right.history)
    if #left_rows == 0 or #left_rows ~= #right_rows then
        return false
    end
    for index, entry in left_rows do
        local other = right_rows[index]
        if
            other == nil
            or entry.tick ~= other.tick
            or entry.actor_kind ~= other.actor_kind
            or entry.actor_name ~= other.actor_name
            or entry.source_mac ~= other.source_mac
            or entry.source_name ~= other.source_name
            or entry.action ~= other.action
            or entry.detail ~= other.detail
        then
            return false
        end
    end
    return true
end

local function control(suffix: string): string
    local address = assert(t.ui_document(p, CHANNEL), "the window has an address")
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

local function scope(): ui_controls.Scope
    return assert(t.ui_document(p, CHANNEL), "the window has an address")
end

-- Requests cross the network and replies redraw; run until one lands.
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

local function open_console(x: number, y: number): ()
    assert(t.hands(p).held == nil, "an empty hand opens the console")
    t.click(p, x, y, assert(t.target_at(p, x, y, "turbine_computer")))
    t.run_ticks(2)
end

-- At round start, the console sharing the APN hub with `steam_core`
-- auto-links before anyone opens it; the console on the empty hub stays
-- unlinked.
local gas_console = assert(t.target_at(p, 5, 4, "turbine_computer"))
local empty_console = assert(t.target_at(p, 3, 4, "turbine_computer"))
assert(
    eventually(function()
        local target = t.field(gas_console, "lunatic/tfs:turbine_target")
        return type(target) == "string" and target ~= ""
    end, 2),
    "console auto-links steam_core at round start before opening"
)
assert(
    t.field(empty_console, "lunatic/tfs:turbine_target") == nil,
    "console with no turbine on its network stays unlinked"
)

-- A console with no turbine on its hub opens unlinked and offers none.
open_console(3, 4)
assert(script_data().linked == false, "an unlinked console discloses no rotor")
assert(script_data().network_online == true, "even while online on its own hub")
assert(ui_controls.find(p, "/unlinked", scope()), "and says so")
assert(not ui_controls.find(p, "/toggle_power", scope()), "with no switch to press")
assert(#ui_controls.rows(script_data().candidates) == 0, "no turbine is offered on an empty hub")
t.ui_close(p, CHANNEL)
t.run_ticks(2)

-- The console on the turbine's hub opens already auto-linked and connects
-- without manual selection.
open_console(5, 4)
assert(script_data().linked == true, "console opens auto-linked to steam_core")
assert(ui_controls.find(p, "/unlinked", scope()) == nil, "no unlinked notice is shown")
local candidates = ui_controls.rows(script_data().candidates)
assert(#candidates == 1, "the working turbine is offered")
assert(candidates[1].selected == true, "the working turbine is already selected")
assert(
    eventually(function()
        return script_data().connected == true
    end, 5),
    "the auto-linked rotor answers over the network without manual selection"
)

-- Linked to a whole line, the window shows the rotor's readout.
local reading = script_data()
assert(reading.kind == "turbine" and reading.linked == true, "the console reads its rotor")
assert(reading.connected == true, "over a whole line")
assert(reading.active == false, "which stands idle")
for _, field in ipairs({ "rpm", "power_w", "integrity", "max_rpm", "max_temperature_k", "intake_k", "intake" }) do
    ui_controls.number(reading[field])
end
assert(ui_controls.number(reading.max_rpm) > 0, "the readout carries the rotor's speed limit")
assert(ui_controls.find(p, "/toggle_power", scope()), "the power switch is drawn")

-- Both readers keep their own window, including updates sent by replies.
t.click(q, 5, 4, assert(t.target_at(q, 5, 4, "turbine_computer")))
t.run_ticks(2)
assert(script_data(q).active == false, "the second reader sees the idle rotor")
check_hub_access()

-- The switch starts the rotor.
t.ui_press(p, control("/toggle_power"))
assert(
    eventually(function()
        return script_data().active == true and script_data(q).active == true
    end, 5),
    "the switch starts the rotor"
)

-- The valve sets the rotor's intake: typed, then stepped up one percent.
local valve = control("/regulate")
t.ui_edit(p, valve, "0.5")
t.ui_press(p, valve, "change")
assert(
    eventually(function()
        return math.abs(ui_controls.number(script_data().intake) - 0.5) < 1e-6
    end, 5),
    "the valve sets the intake"
)
-- Text acts are paced (docs/TGUI.md); let the typed act's window pass.
t.run_seconds(0.6)
t.ui_press(p, control("/regulate/up"))
assert(
    eventually(function()
        return math.abs(ui_controls.number(script_data().intake) - 0.51) < 1e-6
            and math.abs(ui_controls.number(script_data(q).intake) - 0.51) < 1e-6
    end, 5),
    "a step raises it one percent"
)

-- An idle shaft is under tg's 1000 rpm, so the switch stops it again.
t.ui_press(p, control("/toggle_power"))
assert(
    eventually(function()
        return script_data().active == false and script_data(q).active == false
    end, 5),
    "the switch stops the rotor"
)

-- A press crosses the rotor's own halt on the line: the "off" its button
-- offered leaves a stopped rotor stopped, and a late "on" a turning one turning.
local console = t.content_module("power/turbine_console") :: any
assert(console.power_op("off", false) == nil, "a stop that crosses a halt starts nothing")
assert(console.power_op("on", true) == nil, "a start that crosses a start stops nothing")
assert(console.power_op("off", true) == "stop", "off stops a turning rotor")
assert(console.power_op("on", false) == "start", "on starts a still one")

for _, reader in { p, q } do
    local data = script_data(reader)
    local rows = ui_controls.rows(data.candidates)
    assert(data.available == true and #rows == 1, "the rotor stays available to each reader")
    assert(rows[1].mac == candidates[1].mac and rows[1].name == candidates[1].name, "same rotor")
    assert(rows[1].selected == true and data.selected == rows[1].mac, "selection survives refresh")
    assert(data.network_online == true, "each reader keeps its own online network view")
    ui_controls.text(data.self_mac)
end

assert(
    same_history(script_data(p), script_data(q)),
    "both readers receive the same complete ordered history"
)

-- A closed panel stays closed through the remaining reader's next refresh.
check_hub_access()
t.ui_close(q, CHANNEL)
t.move(q, "north")
t.run_seconds(2.2)
assert(t.ui(q, CHANNEL) == nil, "the departed reader's console window is closed")
t.move(q, "south")
t.run_ticks(2)
t.click(q, 5, 4, assert(t.target_at(q, 5, 4, "turbine_computer")))
t.run_ticks(2)
assert(script_data(p).network_online == true, "the surviving reader still receives refreshes")
assert(t.ui(q, CHANNEL) ~= nil, "the returning medic reopened the console")
assert(script_data(q).network_online == true, "the returning reader has a current console view")
t.run_seconds(2.2)
check_hub_access()
