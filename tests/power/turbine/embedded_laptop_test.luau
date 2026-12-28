local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")
local ui_files = require("@helpers/ui_files")

-- Embedded system, connected clients, audit history, and remote laptop `.app`
-- control for the steam turbine:
-- 1. Direct `turbine_computer` control needs no ID, logs as `root`, and shows
--    connected clients and audit history.
-- 2. Clicking a powered laptop onto `turbine_computer` requires engineering
--    access and writes `turbine_control.app` into the laptop's FileStore.
-- 3. Clicking an authenticated laptop directly onto `steam_core` (no console
--    needed) also writes `turbine_control.app` targeting that rotor.
-- 4. Launching `turbine_control.app` on the same hub controls the turbine,
--    logs changes under the authenticated user's name, and lists clients/history.
-- 5. Disconnecting the laptop from a privileged viewer revokes its access;
--    re-downloading clears revocation; walking off-network prevents remote control.
-- 6. A second reader sees the installed app and its deletion.

local CONSOLE_CHANNEL = "turbine"
local REMOTE_CHANNEL = "app.turbine_control"

t.world(
    [==[(
    name: "turbine embedded and laptop control",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "###################",
                "#Ga...............#",
                "#..o..............#",
                "#.................#",
                "#.................#",
                "###################",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (4, 4, "player_spawn", { "jobs": "assistant" }),
                (5, 4, "player_spawn", { "jobs": "engineer" }),
                (2, 1, "apn"),
                (3, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (2, 3, "steam_inlet", "closed", { "dir": "east" }),
                (3, 3, "steam_core", "closed", { "dir": "east" }),
                (4, 3, "steam_exhaust", "closed", { "dir": "east" }),
            ],
            machines: [(3, 4, "turbine_computer")],
            links: [(3, 1, 3, 3), (3, 1, 3, 4)],
            items: [
                (4, 4, "laptop"),
                (4, 2, "id_engineering"),
            ],
        ),
    ],
    roof: [
        "...................",
        "...................",
        "...................",
        "...................",
        "...................",
        "...................",
    ],
)]==],
    0
)

local p = t.join()
t.run_seconds(0.5)

type StepDir = "north" | "south" | "east" | "west"

local function walk(dir: StepDir, steps: number): ()
    for _ = 1, steps do
        t.move(p, dir)
        t.run_ticks(4)
    end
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

local function data_of(channel: string): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(p, channel), "window open on " .. channel))
    return ui_controls.record(panel.data)
end

local function scope_of(channel: string?): ui_controls.Scope
    return assert(t.ui_document(p, channel), "document scope open")
end

local function control(channel: string?, suffix: string): string
    local address = scope_of(channel)
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

local function desktop_files(): { ui_controls.Record }
    local desktop = ui_controls.record(assert(t.ui(p), "laptop desktop is open"))
    return ui_controls.rows(desktop.files or {})
end

local function desktop_data_for(viewer: number): ui_controls.Record
    local state = ui_controls.record(assert(t.ui(viewer), "laptop desktop is open"))
    local script = if state.script then ui_controls.record(state.script) else state
    return ui_controls.record(script.data)
end

local function app_rows_for(viewer: number): { ui_controls.Record }
    return ui_controls.rows(desktop_data_for(viewer).apps or {})
end

local function find_app_file(): ui_controls.Record?
    for _, file in desktop_files() do
        if file.store == "host" and file.name == "turbine_control" and file.ext == "app" then
            return file
        end
    end
    return nil
end

-- 1. Direct `turbine_computer` control (no ID required!): logs as `root`.
t.click(p, 3, 4, assert(t.target_at(p, 3, 4, "turbine_computer")))
t.run_ticks(2)
assert(data_of(CONSOLE_CHANNEL).linked == true, "embedded console auto-links at round start")
assert(
    eventually(function()
        return data_of(CONSOLE_CHANNEL).connected == true
    end, 5),
    "embedded console connects without engineering ID"
)
local embedded_view = data_of(CONSOLE_CHANNEL)
assert(embedded_view.source_mode == "embedded", "console runs in embedded mode")
assert(embedded_view.privileged == true, "embedded console has privileged access")
assert(#ui_controls.rows(embedded_view.clients) >= 1, "embedded console appears in clients")
assert(ui_controls.find(p, "/tab/control", scope_of(CONSOLE_CHANNEL)), "Control tab is pinned")
assert(ui_controls.find(p, "/tab/network", scope_of(CONSOLE_CHANNEL)), "Networking tab is pinned")
assert(ui_controls.find(p, "/tab/logs", scope_of(CONSOLE_CHANNEL)), "Logs tab is pinned")
assert(
    ui_controls.find(p, "/clients", scope_of(CONSOLE_CHANNEL)) == nil,
    "clients section is omitted on initial Control tab"
)
assert(
    ui_controls.find(p, "/history", scope_of(CONSOLE_CHANNEL)) == nil,
    "history section is omitted on initial Control tab"
)
assert(
    ui_controls.find(p, "/regulate/valve/slider", scope_of(CONSOLE_CHANNEL)),
    "intake valve renders RangeControl slider"
)

t.ui_press(p, control(CONSOLE_CHANNEL, "/tab/network"))
t.run_ticks(1)
assert(
    ui_controls.find(p, "/clients", scope_of(CONSOLE_CHANNEL)),
    "clients section is drawn on Networking tab"
)
assert(
    ui_controls.find(p, "/network/current", scope_of(CONSOLE_CHANNEL)),
    "network status section is drawn on Networking tab"
)
assert(
    ui_controls.find(p, "/history", scope_of(CONSOLE_CHANNEL)) == nil,
    "history section stays off Networking tab"
)

t.ui_press(p, control(CONSOLE_CHANNEL, "/tab/logs"))
t.run_ticks(1)
assert(
    ui_controls.find(p, "/history", scope_of(CONSOLE_CHANNEL)),
    "history section is drawn on Logs tab"
)
assert(
    ui_controls.find(p, "/clients", scope_of(CONSOLE_CHANNEL)) == nil,
    "clients section stays off Logs tab"
)

t.ui_press(p, control(CONSOLE_CHANNEL, "/tab/control"))
t.run_ticks(1)
assert(
    ui_controls.find(p, "/toggle_power", scope_of(CONSOLE_CHANNEL)),
    "switching back to Control tab restores power switch"
)

t.ui_press(p, control(CONSOLE_CHANNEL, "/toggle_power"))
assert(
    eventually(function()
        return data_of(CONSOLE_CHANNEL).active == true
    end, 5),
    "embedded console starts turbine"
)
t.ui_edit(p, control(CONSOLE_CHANNEL, "/regulate"), "0.50")
t.ui_press(p, control(CONSOLE_CHANNEL, "/regulate"), "change")
assert(
    eventually(function()
        return math.abs(ui_controls.number(data_of(CONSOLE_CHANNEL).intake) - 0.5) < 1e-6
    end, 5),
    "embedded console regulates intake"
)
t.run_seconds(0.6)
t.ui_press(p, control(CONSOLE_CHANNEL, "/toggle_power"))
assert(
    eventually(function()
        return data_of(CONSOLE_CHANNEL).active == false
    end, 5),
    "embedded console stops turbine"
)

local root_history = ui_controls.rows(data_of(CONSOLE_CHANNEL).history)
assert(#root_history >= 4, "connect, start, regulate, and stop are audited")
local saw_root_connect = false
local saw_root_start = false
local saw_root_intake = false
local saw_root_stop = false
for _, entry in root_history do
    assert(entry.actor_kind == "root", "direct console actions attribute to root")
    assert(entry.actor_name == nil, "root entries carry no user name")
    if entry.action == "connect_client" then
        saw_root_connect = true
    elseif entry.action == "start" then
        saw_root_start = true
    elseif entry.action == "set_intake" and entry.detail == "0.50" then
        saw_root_intake = true
    elseif entry.action == "stop" then
        saw_root_stop = true
    end
end
assert(
    saw_root_connect and saw_root_start and saw_root_intake and saw_root_stop,
    "audit log records root connect, start, intake, and stop events"
)
t.ui_close(p, CONSOLE_CHANNEL)
t.run_ticks(2)

-- 2. Unauthenticated laptop is refused when clicking `turbine_computer`.
laptop.ready(p, 4, 4)
local _ = t.messages(p)
t.click(p, 3, 4, assert(t.target_at(p, 3, 4, "turbine_computer")))
t.run_ticks(2)
local denied_msgs = table.concat(t.messages(p), " | ")
assert(#denied_msgs > 0, "unauthenticated download sends a refusal message")
t.use_self(p)
t.run_ticks(2)
assert(find_app_file() == nil, "unauthenticated laptop receives no .app file")
t.ui_close(p)
t.run_ticks(2)

-- Insert `id_engineering` into the laptop's `card` slot so the operator is authenticated.
walk("east", 1)
walk("north", 2)
t.drop(p)
t.run_ticks(2)
walk("west", 1)
t.click(p, 4, 2, assert(t.target_at(p, 4, 2, "id_engineering")))
t.run_ticks(2)
assert(t.hands(p).held == "id_engineering", "engineering ID card picked up")
t.click(p, 5, 2, assert(t.target_at(p, 5, 2, "laptop")))
t.run_ticks(2)
walk("east", 1)
laptop.take(p, 5, 2)

-- Authenticated laptop clicking `turbine_computer` downloads `turbine_control.app`.
walk("south", 2)
walk("west", 1)
t.click(p, 3, 4, assert(t.target_at(p, 3, 4, "turbine_computer")))
t.run_ticks(2)
t.use_self(p)
t.run_ticks(2)
local downloaded = find_app_file()
assert(downloaded ~= nil, "authenticated laptop downloads turbine_control.app")
local app_uid = ui_controls.number(downloaded.uid)
assert(app_uid == 0, "first downloaded .app file receives uid 0")
local apps_bar_launch = ui_controls.find(p, "/app/" .. tostring(app_uid) .. "/launch", scope_of(nil))
assert(apps_bar_launch ~= nil, "desktop Apps bar renders Launch button for uid 0")

-- Open the `.app` file in Files: it must render read-only (no editable source,
-- no Save/Revert/Rename, no Edit/Source tabs) and expose a Launch button.
ui_files.press(p, { store = "host", uid = app_uid }, "open")
t.run_ticks(2)
local desktop_open = ui_controls.record(assert(t.ui(p), "laptop desktop remains open"))
local editor_state = ui_controls.record(desktop_open.editor)
assert(editor_state.read_only == true, ".app file is marked read-only by the engine")
assert(ui_controls.find(p, "/editor/launch", scope_of(nil)) ~= nil, "opened .app card renders Launch button")
assert(ui_controls.find(p, "/editor/save", scope_of(nil)) == nil, ".app file has no Save button")
assert(ui_controls.find(p, "/editor/revert", scope_of(nil)) == nil, ".app file has no Revert button")
assert(ui_controls.find(p, "/editor/rename-button", scope_of(nil)) == nil, ".app file has no Rename button")
assert(ui_controls.find(p, "/editor/mode", scope_of(nil)) == nil, ".app file has no Edit/Source tabs")
assert(ui_controls.find(p, "/editor/body/0", scope_of(nil)) == nil, ".app file has no source text editor")

-- Launching uid 0 works from the opened App card, the Apps bar, and the file row.
t.ui_press(p, control(nil, "/editor/launch"))
t.run_ticks(2)
assert(t.ui(p, REMOTE_CHANNEL) ~= nil, "launching uid 0 from opened .app card opens remote window")
t.ui_close(p, REMOTE_CHANNEL)
t.run_ticks(2)

t.ui_press(p, control(nil, "/app/" .. tostring(app_uid) .. "/launch"))
t.run_ticks(2)
assert(t.ui(p, REMOTE_CHANNEL) ~= nil, "launching uid 0 from Apps bar opens remote window")
t.ui_close(p, REMOTE_CHANNEL)
t.run_ticks(2)

ui_files.press(p, { store = "host", uid = app_uid }, "launch")
t.run_ticks(2)
assert(t.ui(p, REMOTE_CHANNEL) ~= nil, "launching uid 0 from host drive row opens remote window")
t.ui_close(p, REMOTE_CHANNEL)
t.run_ticks(2)

-- Both readers have the same installed app. Laptop networking separately
-- exercises two readers with different hub access on one refresh.
local q = t.join("engineer")
t.run_ticks(2)
t.drop(p)
t.run_ticks(2)
t.use_item(q, assert(t.target_at(q, 4, 4, "laptop")), "secondary")
t.run_ticks(2)
t.ui_press(p, control(nil, "/workspace/network"))
t.ui_press(p, control(nil, "/network/auto_discover"))
t.run_ticks(2)
local first, second = app_rows_for(p), app_rows_for(q)
assert(#first == 1 and #second == 1, "both readers see the downloaded app")
assert(
    first[1].uid == app_uid and second[1].uid == app_uid and second[1].app_id == "turbine_control",
    "both desktop app rows name the installed file"
)

-- Delete the `.app` file via native Files to prove non-editable `.app` files
-- remain deletable. Both readers see the deletion at the next shared refresh.
ui_files.press(p, { store = "host", uid = app_uid }, "delete")
t.run_ticks(2)
assert(find_app_file() == nil, "installed .app file can be deleted from Files")
t.ui_press(p, control(nil, "/workspace/network"))
t.ui_press(p, control(nil, "/network/auto_discover"))
t.run_ticks(2)
assert(#app_rows_for(p) == 0 and #app_rows_for(q) == 0, "both readers see the deleted app leave the desktop list")
t.ui_close(q)
t.run_ticks(2)
t.ui_close(p)
t.run_ticks(2)
t.move(q, "east")
t.run_ticks(4)
laptop.take(p, 4, 4)

-- 3. Direct download from `steam_core` (no `turbine_computer` involved!).
walk("east", 1)
walk("north", 2)
walk("west", 2)
t.click(p, 3, 3, assert(t.target_at(p, 3, 3, "steam_core")))
t.run_ticks(2)
t.use_self(p)
t.run_ticks(2)
local direct_app = find_app_file()
assert(direct_app ~= nil, "clicking steam_core directly downloads turbine_control.app")
local direct_uid = ui_controls.number(direct_app.uid)
t.ui_close(p)
t.run_ticks(2)

-- 4. Powered laptop auto-discovers the nearby keyless AP; launch app and control turbine.
t.use_self(p)
t.run_ticks(2)
assert(
    eventually(function()
        local net = desktop_data_for(p).network
        if type(net) ~= "table" then
            return false
        end
        local rec = ui_controls.record(net)
        return rec.online == true and rec.auto_discover == true
    end, 3),
    "powered laptop auto-discovers and joins the nearby keyless access point"
)
t.ui_press(p, control(nil, "/app/" .. tostring(direct_uid) .. "/launch"))
t.run_ticks(2)
assert(
    eventually(function()
        local view = t.ui(p, REMOTE_CHANNEL)
        return view ~= nil and ui_controls.record(ui_controls.record(view).data).connected == true
    end, 5),
    "remote laptop app connects to steam_core on the same network"
)

local remote_view = data_of(REMOTE_CHANNEL)
assert(remote_view.source_mode == "remote_app", "remote window reports remote_app mode")
assert(remote_view.network_online == true, "remote window is online")
assert(remote_view.privileged == true, "connected laptop has privileged access")
local laptop_mac = ui_controls.text(remote_view.self_mac)
local found_laptop_client = false
for _, client in ui_controls.rows(remote_view.clients) do
    if client.mac == laptop_mac and client.kind == "laptop" then
        found_laptop_client = true
    end
end
assert(found_laptop_client, "laptop appears in rotor's connected clients")

t.ui_press(p, control(REMOTE_CHANNEL, "/toggle_power"))
assert(
    eventually(function()
        return data_of(REMOTE_CHANNEL).active == true
    end, 5),
    "remote laptop app starts turbine"
)
t.run_seconds(0.4)
t.ui_press(p, control(REMOTE_CHANNEL, "/toggle_power"))
assert(
    eventually(function()
        return data_of(REMOTE_CHANNEL).active == false
    end, 5),
    "remote laptop app stops turbine"
)

local user_history = ui_controls.rows(data_of(REMOTE_CHANNEL).history)
local saw_user_start = false
local saw_user_connect = false
for _, entry in user_history do
    if entry.action == "start" and entry.actor_kind == "user" then
        assert(
            type(entry.actor_name) == "string" and #(entry.actor_name :: string) > 0,
            "laptop actions log the authenticated user name"
        )
        saw_user_start = true
    elseif entry.action == "connect_client" and entry.actor_kind == "user" then
        saw_user_connect = true
    end
end
assert(
    saw_user_start and saw_user_connect,
    "audit history records authenticated user connect and start"
)

-- 5. Disconnect laptop from privileged `turbine_computer`: revokes laptop access.
t.ui_close(p, REMOTE_CHANNEL)
t.ui_close(p)
t.run_ticks(2)
walk("east", 2)
walk("south", 2)
walk("west", 1)
t.drop(p)
t.run_ticks(2)
t.click(p, 3, 4, assert(t.target_at(p, 3, 4, "turbine_computer")))
t.run_ticks(2)
assert(
    eventually(function()
        return data_of(CONSOLE_CHANNEL).connected == true
    end, 5),
    "console reconnects to rotor"
)
local console_clients = ui_controls.rows(data_of(CONSOLE_CHANNEL).clients)
local laptop_index: number? = nil
for index, client in console_clients do
    if client.mac == laptop_mac then
        laptop_index = index - 1
        break
    end
end
assert(laptop_index ~= nil, "console sees connected laptop in client roster")
t.ui_press(p, control(CONSOLE_CHANNEL, "/tab/network"))
t.run_ticks(1)
t.ui_press(p, control(CONSOLE_CHANNEL, "/clients/" .. tostring(laptop_index) .. "/disconnect"))
assert(
    eventually(function()
        for _, client in ui_controls.rows(data_of(CONSOLE_CHANNEL).clients) do
            if client.mac == laptop_mac then
                return false
            end
        end
        return true
    end, 5),
    "disconnecting removes laptop from connected clients"
)
t.ui_press(p, control(CONSOLE_CHANNEL, "/tab/logs"))
t.run_ticks(1)
assert(
    ui_controls.find(p, "/history", scope_of(CONSOLE_CHANNEL)),
    "Logs tab renders audit history after disconnect"
)
local saw_disconnect = false
for _, entry in ui_controls.rows(data_of(CONSOLE_CHANNEL).history) do
    if entry.action == "disconnect_client" and entry.detail == laptop_mac then
        saw_disconnect = true
    end
end
assert(saw_disconnect, "disconnect_client is recorded in Logs")
t.ui_close(p, CONSOLE_CHANNEL)
t.run_ticks(2)

-- Revoked laptop cannot control the turbine.
laptop.take(p, 4, 4)
t.use_self(p)
t.run_ticks(2)
t.ui_press(p, control(nil, "/app/" .. tostring(direct_uid) .. "/launch"))
t.run_ticks(2)
assert(
    eventually(function()
        return data_of(REMOTE_CHANNEL).revoked == true
    end, 5),
    "revoked laptop sees revoked status on reconnect"
)
assert(data_of(REMOTE_CHANNEL).connected == false, "revoked laptop is disconnected")
assert(assert(t.structure_at(3, 3)).state == "closed", "turbine remains stopped")

-- Re-downloading directly from `steam_core` clears revocation and restores access.
t.ui_close(p, REMOTE_CHANNEL)
t.ui_close(p)
t.run_ticks(2)
walk("east", 1)
walk("north", 2)
walk("west", 2)
t.click(p, 3, 3, assert(t.target_at(p, 3, 3, "steam_core")))
t.run_ticks(2)
t.use_self(p)
t.run_ticks(2)
local refreshed_app = assert(find_app_file(), "re-downloaded app present")
t.ui_press(p, control(nil, "/app/" .. tostring(ui_controls.number(refreshed_app.uid)) .. "/launch"))
assert(
    eventually(function()
        return data_of(REMOTE_CHANNEL).connected == true and data_of(REMOTE_CHANNEL).revoked == false
    end, 5),
    "re-downloading from steam_core re-authorizes laptop"
)

-- Walking outside the AP's 10-tile radius takes the laptop off-network.
walk("east", 12)
t.run_seconds(0.8)
assert(
    eventually(function()
        return data_of(REMOTE_CHANNEL).network_online == false
    end, 5),
    "walking out of AP radius takes remote app offline"
)
assert(data_of(REMOTE_CHANNEL).connected == false, "off-network laptop cannot reach rotor")
assert(assert(t.structure_at(3, 3)).state == "closed", "off-network turbine stays stopped")
assert(#t.ledger_rows("script_error") == 0, "no script errors throughout embedded/laptop workflow")
