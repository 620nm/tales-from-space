local ui_controls = require("@helpers/ui_controls")

local CHANNEL = "station_ai"
local RPM_KEY = "lunatic/tfs:ui.station_ai.turbine.rpm"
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
                (7, 1, "station_ai_uplink"),
                (12, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (4, 2, "player_spawn"),
                (10, 3, "steam_inlet", "closed", { "dir": "east" }),
                (11, 3, "steam_core", "closed", { "dir": "east" }),
                (12, 3, "steam_exhaust", "closed", { "dir": "east" }),
            ],
            machines: [(8, 1, "network_router", { "device_link_1": "network_card" })],
            links: [(8, 1, 7, 1), (8, 1, 12, 1), (12, 1, 11, 3)],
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
t.run_seconds(3)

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

local function has_rpm_reading(focus: ui_controls.Record): boolean
    if type(focus.details) ~= "table" then
        return false
    end
    for _, value in ui_controls.rows(focus.details) do
        if type(value.keyed) == "table" then
            local keyed = ui_controls.record(value.keyed)
            if type(keyed.reference) == "table" then
                local reference = ui_controls.record(keyed.reference)
                if reference.pack == RPM_KEY then
                    return true
                end
            end
        end
    end
    return false
end

local function has_value_arg(focus: ui_controls.Record): boolean
    if type(focus.details) ~= "table" then
        return false
    end
    for _, value in ui_controls.rows(focus.details) do
        if type(value.keyed) == "table" then
            local keyed = ui_controls.record(value.keyed)
            if type(keyed.reference) == "table" then
                local reference = ui_controls.record(keyed.reference)
                if reference.pack == RPM_KEY and type(keyed.args) == "table" then
                    for _, item in ui_controls.rows(keyed.args) do
                        if item.name == "value" and type(item.value) == "table" then
                            local arg = ui_controls.record(item.value)
                            return type(arg.plain) == "string" and arg.plain ~= ""
                        end
                    end
                end
            end
        end
    end
    return false
end

local function has_history_or_client_details(focus: ui_controls.Record): boolean
    if focus.history ~= nil or focus.clients ~= nil then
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

assert(panel_data().online == true, "the uplink is live on its router")
t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)
local remote_core = assert(device_at(CORE_X, CORE_Y), "the AI sees the remote turbine on the router tree")
local remote_mac = ui_controls.text(remote_core.mac)
t.ui_press(ai, "ai/device/" .. remote_mac)

assert(
    eventually(function()
        local focus = panel_data().focus
        return type(focus) == "table" and has_rpm_reading(ui_controls.record(focus))
    end, 8),
    "selecting the remote turbine yields its addressed status reading"
)

local focus = ui_controls.record(assert(panel_data().focus, "the selected turbine details are visible"))
assert(focus.mac == remote_mac, "the addressed reply belongs to the selected turbine")
assert(has_value_arg(focus), "the turbine RPM reading carries its disclosed value")
assert(not has_history_or_client_details(focus), "the station AI view omits turbine history and client details")

local remote_ap = assert(t.structure_at(REMOTE_AP_X, 1), "the remote hub access point is present")
assert(t.destroy(remote_ap.entity) == nil, "the remote access point is physically disconnected")
assert(
    eventually(function()
        return device_at(CORE_X, CORE_Y) == nil
    end, 3),
    "the turbine disappears when its network link is lost"
)
assert(t.structure_at(CORE_X, CORE_Y) ~= nil, "the disconnected turbine remains in the world")
