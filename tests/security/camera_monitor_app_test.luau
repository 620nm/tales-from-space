local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")
local ui_files = require("@helpers/ui_files")

-- Downloadable `camera_monitor.app` laptop client:
-- 1. An unprivileged assistant (no security ID) can download `camera_monitor.app`
--    from a powered `security_camera_console` and launch it.
-- 2. Laptop app enforces strictly single-camera monitoring (`max_panes = 1`, no fullscreen,
--    no multi-pane layout presets).
-- 3. Camera selection and switches toggle live on the single pane.
-- 4. Disconnecting the laptop from the embedded console tears down the remote session.
-- 5. A console names only the laptops on its own network.
local CONSOLE_CHANNEL = "security_cameras"
local REMOTE_CHANNEL = "app.camera_monitor"

t.world(
    [==[(
    name: "camera monitor app bench",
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
                "############",
                "#G.o..o....#",
                "#..........#",
                "#..........#",
                "############",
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
            ],
            structures: [
                (4, 2, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "apn", { "device_link_1": "network_card", "mount": "north" }),
                (3, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (4, 1, "security_camera", { "mount": "north" }),
                (7, 1, "security_camera", { "mount": "north" }),
            ],
            machines: [
                (4, 3, "security_camera_console"),
            ],
            items: [
                (4, 2, "laptop"),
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
    0
)

local p = t.join("assistant")
t.run_seconds(3.0)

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

local function data_of(channel: string): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(p, channel), "window open on " .. channel))
    return ui_controls.record(panel.data)
end

local function control(channel: string?, suffix: string): string
    local address = assert(t.ui_document(p, channel), "document scope open")
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

local function find_app_file(): ui_controls.Record?
    local desktop = ui_controls.record(assert(t.ui(p), "laptop desktop open"))
    for _, file in ui_controls.rows(desktop.files or {}) do
        if file.store == "host" and file.name == "camera_monitor" and file.ext == "app" then
            return file
        end
    end
    return nil
end

-- 1. Unprivileged assistant (no security ID) downloads `camera_monitor.app`.
laptop.ready(p, 4, 2)
t.click(p, 4, 3, assert(t.target_at(p, 4, 3, "security_camera_console")))
t.run_ticks(2)
t.use_self(p)
t.run_ticks(2)
local app = assert(find_app_file(), "unprivileged assistant downloads camera_monitor.app")
local app_uid = ui_controls.number(app.uid)

-- 2. Launch `camera_monitor.app` without security access and verify strict single-camera limit.
ui_files.press(p, { store = "host", uid = app_uid }, "open")
t.run_ticks(2)
t.ui_press(p, control(nil, "/editor/launch"))
t.run_ticks(2)
assert(t.ui(p, REMOTE_CHANNEL) ~= nil, "camera_monitor.app opens without security ID")
assert(
    eventually(function()
        return #ui_controls.rows(data_of(REMOTE_CHANNEL).cameras or {}) == 2
    end, 6),
    "laptop app discovers cameras across the connected network"
)
local remote_view = data_of(REMOTE_CHANNEL)
assert(remote_view.source_mode == "remote_app", "runs in remote_app mode")
assert(
    remote_view.privileged == false and remote_view.clients == nil and remote_view.history == nil,
    "a remote assistant sees no client list or connection history"
)
assert(remote_view.max_panes == 1, "laptop app enforces single-camera limit")
assert(remote_view.allow_fullscreen == false, "laptop app disables fullscreen")
assert(#ui_controls.rows(remote_view.panes or {}) == 1, "laptop app starts with one pane")
local remote_scope = assert(t.ui_document(p, REMOTE_CHANNEL), "remote app scope open")
assert(ui_controls.find(p, "/add-pane", remote_scope) == nil, "remote app omits + Pane")
assert(ui_controls.find(p, "/layout/2x2", remote_scope) == nil, "remote app omits multi-pane presets")

-- 3. Select a camera feed and toggle a switch live on the single pane.
local cams = ui_controls.rows(remote_view.cameras or {})
local cam_mac = ui_controls.text(cams[1].mac)
t.ui_edit(p, control(REMOTE_CHANNEL, "/pane/1/select"), cam_mac)
t.ui_press(p, control(REMOTE_CHANNEL, "/pane/1/select"), "change")
t.run_ticks(3)
assert(ui_controls.rows(data_of(REMOTE_CHANNEL).panes or {})[1].online == true, "laptop streams camera")

t.ui_press(p, control(REMOTE_CHANNEL, "/pane/1/switch/color"))
t.run_ticks(1)
assert(ui_controls.rows(data_of(REMOTE_CHANNEL).panes or {})[1].color == false, "switch toggles live")

-- 4. Disconnecting the laptop from the embedded console closes the remote session.
t.drop(p)
t.run_ticks(2)
t.click(p, 4, 3, assert(t.target_at(p, 4, 3, "security_camera_console")))
t.run_ticks(2)
local console_clients = ui_controls.rows(data_of(CONSOLE_CHANNEL).clients or {})
local laptop_idx: number? = nil
for i, row in console_clients do
    if row.kind == "laptop" then
        laptop_idx = i - 1
        break
    end
end
assert(laptop_idx ~= nil, "embedded console lists active laptop session")
t.ui_press(p, control(CONSOLE_CHANNEL, "/tab/network"))
t.run_ticks(1)
t.ui_press(p, control(CONSOLE_CHANNEL, "/clients/" .. tostring(laptop_idx) .. "/disconnect"))
t.run_ticks(2)
assert(t.ui(p, REMOTE_CHANNEL) == nil, "disconnecting laptop closes camera_monitor.app")
assert(#t.ledger_rows("script_error") == 0, "no script errors throughout camera_monitor.app flow")

-- 5. Two access points, each on the outlet of its own power grid, and no router
-- between them. The console lists the laptop beside it on its own network, and
-- no longer once the laptop has moved to the other one.
t.world(
    [==[(
    name: "camera monitor two networks",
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
                "############",
                "#G..o..o..G#",
                "#..........#",
                "#..........#",
                "############",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (4, 2, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "apn", { "device_link_1": "network_card", "mount": "north" }),
                (9, 1, "apn", { "device_link_1": "network_card", "mount": "north" }),
                (3, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (8, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
            ],
            machines: [
                (4, 3, "security_camera_console"),
            ],
            labels: [
                (3, 1, "West AP"),
                (8, 1, "East AP"),
            ],
            items: [
                (4, 2, "laptop"),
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
    0
)

p = t.join("assistant")
t.run_seconds(3.0)

local function app_parent(): unknown
    return ui_controls.record(data_of(REMOTE_CHANNEL).network).parent_name
end

local function console_lists_laptop(): boolean
    for _, row in ui_controls.rows(data_of(CONSOLE_CHANNEL).clients or {}) do
        if row.kind == "laptop" then
            return true
        end
    end
    return false
end

laptop.ready(p, 4, 2)
t.click(p, 4, 3, assert(t.target_at(p, 4, 3, "security_camera_console")))
t.run_ticks(2)
t.use_self(p)
t.run_ticks(2)
local second_app = assert(find_app_file(), "the second laptop downloads the app")
ui_files.press(p, { store = "host", uid = ui_controls.number(second_app.uid) }, "open")
t.run_ticks(2)
t.ui_press(p, control(nil, "/editor/launch"))
t.run_ticks(2)
local panels: { [string]: boolean } = {}
for _, row in t.ledger_rows("link_accepted") do
    if row.role == "hub" then
        local panel = tostring(row.parent)
        assert(not panels[panel], "each access point is wired to its own panel")
        panels[panel] = true
    end
end
assert(eventually(function()
    return app_parent() == "West AP"
end, 6), "the laptop starts on the console's network")
t.drop(p)
t.run_ticks(2)
t.click(p, 4, 3, assert(t.target_at(p, 4, 3, "security_camera_console")))
t.run_ticks(2)
assert(ui_controls.record(data_of(CONSOLE_CHANNEL).network).parent_name == "West AP", "the console is on the west network")
assert(eventually(console_lists_laptop, 3), "the console lists a laptop on its own network")

local east: number? = nil
for index, hub in ui_controls.rows(ui_controls.record(data_of(REMOTE_CHANNEL).network).hubs or {}) do
    if hub.name == "East AP" then
        east = index - 1
    end
end
t.ui_press(p, control(REMOTE_CHANNEL, "/tab/network"))
t.run_ticks(1)
t.ui_press(p, control(REMOTE_CHANNEL, "/network/hubs/" .. tostring(assert(east, "the east network is in range")) .. "/join"))
assert(eventually(function()
    return app_parent() == "East AP"
end, 3), "the laptop moves to the other network")
assert(eventually(function()
    return not console_lists_laptop()
end, 5), "the console does not name a laptop on another network")
assert(t.ui(p, REMOTE_CHANNEL) ~= nil, "whose app is still open")
assert(#t.ledger_rows("script_error") == 0, "no script errors across two networks")
