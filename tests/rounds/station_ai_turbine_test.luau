local ui_controls = require("@helpers/ui_controls")

local CHANNEL = "station_ai"
local RPM_KEY = "lunatic/tfs:ui.station_ai.turbine.rpm"
local INTAKE_KEY = "lunatic/tfs:ui.station_ai.turbine.intake"
local STATE_KEY = "lunatic/tfs:ui.station_ai.turbine.state"
local RUNNING_STATE = "lunatic/tfs:ui.station_ai.turbine.running"
local STOPPED_STATE = "lunatic/tfs:ui.station_ai.turbine.stopped"
local HISTORY_FIELD = "lunatic/tfs:device_history"
local CORE_X = 11
local CORE_Y = 3
local REMOTE_AP_X = 12

local MAP = [==[ (
    name: "station AI routed turbine status",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "################",
                "#G.o........o..#",
                "#..............#",
                "#..............#",
                "#..............#",
                "################",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 13, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 14, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (2, 1, "apn"),
                (7, 1, "access_point", { "device_link_1": "network_card" }),
                (7, 1, "player_spawn", { "jobs": "ai" }),
                (12, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (10, 2, "player_spawn", { "jobs": "assistant" }),
                (10, 3, "steam_inlet", "closed", { "dir": "east" }),
                (11, 3, "steam_core", "closed", { "dir": "east" }),
                (12, 3, "steam_exhaust", "closed", { "dir": "east" }),
            ],
            machines: [(8, 1, "network_router", { "device_link_1": "network_card" }), (11, 2, "turbine_computer")],
            links: [(8, 1, 7, 1), (8, 1, 12, 1), (12, 1, 11, 3), (12, 1, 11, 2)],
        ),
    ],
    roof: [
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
    ],
)]==]

t.world(MAP, 0, "space_station")
local ai = t.join("ai")
local crew = t.join("assistant")
t.run_seconds(3)
local rotor_target = assert(t.target_at(ai, CORE_X, CORE_Y, "steam_core"), "the live rotor has a test target")

local function panel_data(): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(ai, CHANNEL), "the station AI panel is open"))
    return ui_controls.record(panel.data)
end

local function device_at(x: number, y: number): ui_controls.Record?
    for _, device in ui_controls.rows(panel_data().devices) do
        if device.x == x and device.y == y then
            return device
        end
    end
    return nil
end

local function detail_argument(focus: ui_controls.Record, key: string, argument: string): ui_controls.Record?
    if type(focus.details) ~= "table" then
        return nil
    end
    for _, value in ui_controls.rows(focus.details) do
        if type(value.keyed) == "table" then
            local keyed = ui_controls.record(value.keyed)
            if type(keyed.reference) == "table" then
                local reference = ui_controls.record(keyed.reference)
                if reference.pack == key and type(keyed.args) == "table" then
                    for _, item in ui_controls.rows(keyed.args) do
                        if item.name == argument and type(item.value) == "table" then
                            return ui_controls.record(item.value)
                        end
                    end
                end
            end
        end
    end
    return nil
end

local function numeric_reading(focus: ui_controls.Record, key: string): number?
    local value = detail_argument(focus, key, "value")
    return if value ~= nil and type(value.plain) == "string" then tonumber(value.plain) else nil
end

local function has_operation(focus: ui_controls.Record, id: string): boolean
    if type(focus.actions) ~= "table" then
        return false
    end
    for _, operation in ui_controls.rows(focus.actions) do
        if operation.id == id then
            return true
        end
    end
    return false
end

local function latest_audit_is(action: string, actor_kind: string): boolean
    local history = t.field(rotor_target, HISTORY_FIELD)
    if type(history) ~= "table" then
        return false
    end
    local rows = ui_controls.rows(history)
    local latest = rows[#rows]
    if type(latest) ~= "table" then
        return false
    end
    local entry = ui_controls.record(latest)
    return entry.action == action and entry.actor_kind == actor_kind
end

local function selected_focus(): ui_controls.Record?
    local focus = panel_data().focus
    if type(focus) ~= "table" then
        return nil
    end
    return ui_controls.record(focus)
end

local function has_reference_arg(focus: ui_controls.Record, key: string, argument: string, expected: string): boolean
    local value = detail_argument(focus, key, argument)
    return value ~= nil and type(value.ref) == "table" and ui_controls.record(value.ref).pack == expected
end

local function has_history_or_client_details(focus: ui_controls.Record): boolean
    if focus.history ~= nil or focus.clients ~= nil or focus.silicon ~= nil or focus.actor_kind ~= nil
        or focus.privileged ~= nil
    then
        return true
    end
    if type(focus.details) ~= "table" then
        return false
    end
    for _, value in ui_controls.rows(focus.details) do
        if type(value.keyed) == "table" then
            local keyed = ui_controls.record(value.keyed)
            if type(keyed.reference) == "table" then
                local reference = ui_controls.record(keyed.reference)
                if type(reference.pack) == "string" then
                    if string.find(reference.pack, "history", 1, true) ~= nil
                        or string.find(reference.pack, "client", 1, true) ~= nil
                    then
                        return true
                    end
                end
            end
        end
    end
    return false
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

assert(panel_data().online == true, "the access point is live on its router")
t.click(crew, 11, 2, assert(t.target_at(crew, 11, 2, "turbine_computer")))
t.run_seconds(1)
t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)
local remote_core = assert(device_at(CORE_X, CORE_Y), "the AI sees the remote turbine on the router tree")
local remote_mac = ui_controls.text(remote_core.mac)
t.ui_press(ai, "ai/device/" .. remote_mac)

assert(
    eventually(function()
        local current = selected_focus()
        return current ~= nil and numeric_reading(current, RPM_KEY) ~= nil
    end, 8),
    "selecting the remote turbine yields its addressed status reading"
)

local focus = assert(selected_focus(), "the selected turbine details are visible")
assert(focus.mac == remote_mac, "the addressed reply belongs to the selected turbine")
assert(numeric_reading(focus, RPM_KEY) ~= nil, "the turbine RPM reading carries its disclosed value")
local intake_before = assert(numeric_reading(focus, INTAKE_KEY), "the turbine exposes its live intake setting")
assert(intake_before == 50, "the real rotor starts at its 50 percent intake setting")
assert(
    has_reference_arg(focus, STATE_KEY, "state", STOPPED_STATE)
        and has_operation(focus, "turbine.start")
        and not has_operation(focus, "turbine.stop"),
    "a stopped rotor exposes its live stopped state and start control"
)
assert(
    has_operation(focus, "turbine.increase")
        and has_operation(focus, "turbine.decrease")
        and not has_operation(focus, "turbine.disconnect_client"),
    "the AI gets bounded intake controls without client administration"
)
assert(not has_history_or_client_details(focus), "the station AI view omits turbine history and client details")
-- Pause on a selected, connected rotor through a full sample lifetime.
for _ = 1, 4 do
    t.run_seconds(1)
    local refreshed = assert(selected_focus(), "the focus stays on the rotor while polling")
    assert(
        numeric_reading(refreshed, INTAKE_KEY) == intake_before and has_operation(refreshed, "turbine.decrease"),
        "a responsive rotor keeps its controls during a background status refresh"
    )
end
t.ui_press(ai, "ai/do/turbine.decrease")
assert(
    eventually(function()
        local current = selected_focus()
        return current ~= nil and current.mac == remote_mac
            and numeric_reading(current, INTAKE_KEY) == intake_before - 5
    end, 8),
    "the routed decrease order returns a fresh five point intake reading"
)
local decreased = assert(selected_focus(), "the decreased intake is selected")
assert(latest_audit_is("set_intake", "silicon"), "the rotor audit attributes intake changes to silicon")
assert(not has_history_or_client_details(decreased), "the intake reply keeps rotor audit data private")
t.ui_press(ai, "ai/do/turbine.increase")
assert(
    eventually(function()
        local current = selected_focus()
        return current ~= nil and current.mac == remote_mac
            and numeric_reading(current, INTAKE_KEY) == intake_before
    end, 8),
    "the routed increase order restores the live intake reading"
)
local restored = assert(selected_focus(), "the restored intake is selected")
assert(not has_history_or_client_details(restored), "the station AI still receives no history or client roster")

t.ui_press(ai, "ai/do/turbine.start")
assert(
    eventually(function()
        local current = selected_focus()
        local section = t.structure_at(CORE_X, CORE_Y)
        return current ~= nil and current.mac == remote_mac
            and has_reference_arg(current, STATE_KEY, "state", RUNNING_STATE)
            and has_operation(current, "turbine.stop")
            and not has_operation(current, "turbine.start")
            and type(section) == "table"
            and ui_controls.record(section).state == "running"
    end, 8),
    "the routed start order turns the real assembly and refreshes its controls"
)
local started = assert(selected_focus(), "the running turbine remains selected")
assert(latest_audit_is("start", "silicon"), "the rotor audit attributes starts to silicon")
assert(not has_history_or_client_details(started), "the start reply does not expose rotor audit data")

t.ui_press(ai, "ai/do/turbine.stop")
assert(
    eventually(function()
        local current = selected_focus()
        local section = t.structure_at(CORE_X, CORE_Y)
        return current ~= nil and current.mac == remote_mac
            and has_reference_arg(current, STATE_KEY, "state", STOPPED_STATE)
            and has_operation(current, "turbine.start")
            and not has_operation(current, "turbine.stop")
            and type(section) == "table"
            and ui_controls.record(section).state == "closed"
    end, 8),
    "the routed stop order shuts the real assembly and refreshes its controls"
)
local stopped = assert(selected_focus(), "the stopped turbine remains selected")
assert(latest_audit_is("stop", "silicon"), "the rotor audit attributes stops to silicon")
assert(not has_history_or_client_details(stopped), "the stop reply still omits audit and roster data")

-- A second operator changes the regulator before the AI's displayed
-- sample expires. Its stale relative order must leave that change alone.
local console = assert(t.ui_document(crew, "turbine"))
local step = "doc/" .. console.document .. "/" .. console.generation .. "/regulate/up"
t.ui_press(crew, step)
assert(eventually(function()
    return latest_audit_is("set_intake", "root")
end, 1), "the local console moves the regulator first")
local cached = assert(selected_focus())
assert(numeric_reading(cached, INTAKE_KEY) == 50, "the AI still sees its previous sample")
t.ui_press(ai, "ai/do/turbine.decrease")
assert(eventually(function()
    local current = selected_focus()
    if current == nil or numeric_reading(current, INTAKE_KEY) ~= 51 then
        return false
    end
    for _, row in ui_controls.rows(current.details) do
        local keyed = ui_controls.record(row.keyed)
        if ui_controls.record(keyed.reference).pack == "lunatic/tfs:ui.station_ai.turbine.refused" then
            return true
        end
    end
    return false
end, 4), "the order is refused and the AI gets the console's actual setting")
assert(latest_audit_is("set_intake", "root"), "no stale silicon write appears in the audit")

local remote_ap = assert(t.structure_at(REMOTE_AP_X, 1), "the remote hub access point is present")
assert(t.destroy(remote_ap.entity) == nil, "the remote access point is physically disconnected")
assert(
    eventually(function()
        return device_at(CORE_X, CORE_Y) == nil and panel_data().focus == nil
    end, 3),
    "the AI loses focus and the turbine disappears when its network link is lost"
)
local intact_core = t.structure_at(CORE_X, CORE_Y)
assert(intact_core ~= nil and ui_controls.record(intact_core).state == "closed", "link loss leaves the stopped turbine intact")
