local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")

-- Wireless laptop networking, AP access policy, auto-discover, and audit logs:
-- 1. Powered laptop auto-discovers and joins the nearest accessible keyless AP
--    while skipping locked APNs and inaccessible keyed APs.
-- 2. Laptop desktop exposes Networking and Logs tabs alongside Files and
--    records `network_join` in its audit history.
-- 3. Manual Disconnect disables Auto-discover, logs `network_disconnect`, and
--    stays disconnected across subsequent network sweeps.
-- 4. Keyed APs refuse joining without matching access (`access_denied`) both
--    in UI and server-side; seating `id_engineering` in the laptop's `card`
--    slot unlocks manual join.
-- 5. Re-enabling Auto-discover reconnects to the nearest AP, automatically
--    roams to the keyed engineering AP when walking out of the first AP's
--    range, and records both roaming disconnect and join audit entries.
-- 6. Powering the laptop off releases its link and powering back on
--    auto-reconnects cleanly with Auto-discover preserved.
-- 7. Multiple viewers opening a floor laptop keep per-viewer access verdicts
--    isolated across refreshes and network sweeps.

t.world(
    [==[(
    name: "laptop wireless networking",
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
                "##################",
                "#G.o..o..........#",
                "#................#",
                "#................#",
                "#................#",
                "##################",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (4, 2, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "apn", { "device_link_1": "network_card", "mount": "north" }),
                (4, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (13, 1, "access_point", { "device_link_1": "network_card", "access": "station.engineering", "mount": "north" }),
            ],
            labels: [
                (2, 1, "Room APN"),
                (4, 1, "Public AP"),
                (13, 1, "Engineering AP"),
            ],
            mobs: [
                (2, 3, "android_shell"),
            ],
            items: [
                (4, 2, "laptop"),
                (5, 2, "id_engineering"),
            ],
        ),
    ],
    roof: [
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
    ],
)]==],
    0
)

local p = t.join("assistant")
-- Allow corded access points and the APN to energize and come online.
t.run_seconds(2.0)

type StepDir = "north" | "south" | "east" | "west"

local function walk_player(player: number, dir: StepDir, steps: number): ()
    for _ = 1, steps do
        t.move(player, dir)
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

local function scope_of(player: number): ui_controls.Scope
    return assert(t.ui_document(player), "laptop document scope is open")
end

local function control(player: number, suffix: string): string
    local address = scope_of(player)
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

local function desktop_data(player: number): ui_controls.Record
    local state = ui_controls.record(assert(t.ui(player), "laptop desktop is open"))
    local script = if state.script then ui_controls.record(state.script) else state
    return ui_controls.record(script.data)
end

local function net_of(player: number): ui_controls.Record
    return ui_controls.record(assert(desktop_data(player).network, "desktop exposes network snapshot"))
end

local function history_of(player: number): { ui_controls.Record }
    return ui_controls.rows(desktop_data(player).history or {})
end

local function require_hub(player: number, name: string): (ui_controls.Record, number)
    local hubs = ui_controls.rows(net_of(player).hubs or {})
    for index, hub in hubs do
        if hub.name == name then
            return hub, index - 1
        end
    end
    error("expected nearby hub: " .. name)
end

local function has_history_action(player: number, action: string): boolean
    for _, entry in history_of(player) do
        if entry.action == action then
            return true
        end
    end
    return false
end

-- Map-placed `android_shell` mob smoke check.
assert(
    t.target_at(p, 2, 3, "name:android shell") ~= nil,
    "map-placed android_shell mob spawns on the level"
)

-- 1. Auto-discover nearest keyless AP on power-on without joining APN or keyed AP2.
laptop.ready(p, 4, 2)
t.use_self(p)
t.run_ticks(2)

assert(
    eventually(function()
        local net = net_of(p)
        return net.online == true and net.auto_discover == true
    end, 3),
    "powered laptop auto-discovers and joins the nearest available access point"
)

local initial_net = net_of(p)
assert(
    initial_net.parent_name == "Public AP",
    "auto-discover selects nearest keyless Public AP, got: " .. tostring(initial_net.parent_name)
)
local ap1_mac = ui_controls.text(initial_net.parent_mac)

-- 2. Laptop desktop exposes Networking and Logs tabs alongside Files.
assert(ui_controls.find(p, "/workspace/files", scope_of(p)) ~= nil, "Files tab is rendered")
assert(ui_controls.find(p, "/workspace/network", scope_of(p)) ~= nil, "Networking tab is rendered")
assert(ui_controls.find(p, "/workspace/logs", scope_of(p)) ~= nil, "Logs tab is rendered")

t.ui_press(p, control(p, "/workspace/network"))
t.run_ticks(1)
assert(ui_controls.find(p, "/network/current", scope_of(p)) ~= nil, "current network section is drawn")
assert(ui_controls.find(p, "/network/disconnect", scope_of(p)) ~= nil, "disconnect button is drawn")
assert(ui_controls.find(p, "/network/auto_discover", scope_of(p)) ~= nil, "auto-discover toggle is drawn")
assert(ui_controls.find(p, "/network/hubs", scope_of(p)) ~= nil, "available hubs list is drawn")

local ap1_row, _ = require_hub(p, "Public AP")
local ap2_row, _ = require_hub(p, "Engineering AP")
local apc_row, apc_idx = require_hub(p, "Room APN")

assert(ap1_row.connected == true and ap1_row.available == true, "Public AP is joined and available")
assert(ap1_row.mac == ap1_mac, "Public AP MAC matches parent_mac")
assert(
    ap2_row.connected == false and ap2_row.available == false and ap2_row.refusal == "access_denied",
    "Engineering AP reports access_denied without engineering ID"
)
assert(
    apc_row.connected == false
        and apc_row.locked == true
        and apc_row.available == false
        and apc_row.refusal == "locked",
    "locked Room APN is listed as locked and unavailable"
)
local ap2_mac = ui_controls.text(ap2_row.mac)

local apc_join = ui_controls.node(p, "/network/hubs/" .. tostring(apc_idx) .. "/join", scope_of(p))
assert(apc_join.disabled == true, "locked APN join button is disabled")

t.ui_press(p, control(p, "/workspace/logs"))
t.run_ticks(1)
assert(ui_controls.find(p, "/history", scope_of(p)) ~= nil, "Logs tab draws audit history")
assert(has_history_action(p, "network_join"), "network_join is recorded in laptop Logs")

-- 3. Manual Disconnect turns Auto-discover OFF and stays disconnected across sweeps.
t.ui_press(p, control(p, "/workspace/network"))
t.run_ticks(1)
t.ui_press(p, control(p, "/network/disconnect"))
assert(
    eventually(function()
        local net = net_of(p)
        return net.online == false and net.auto_discover == false
    end, 3),
    "manual disconnect releases the link and turns auto-discover off"
)

t.run_seconds(1.5)
assert(
    net_of(p).online == false and net_of(p).auto_discover == false,
    "laptop stays disconnected across sweeps while auto-discover is off"
)
assert(has_history_action(p, "network_disconnect"), "network_disconnect is recorded in laptop Logs")

-- 4. Keyed AP refuses join without ID (UI disabled and server-side refusal);
--    seating `id_engineering` enables manual join.
local ap2_before, ap2_before_idx = require_hub(p, "Engineering AP")
assert(
    ap2_before.available == false and ap2_before.refusal == "access_denied",
    "Engineering AP remains access_denied before seating ID"
)
local ap2_disabled_join =
    ui_controls.node(p, "/network/hubs/" .. tostring(ap2_before_idx) .. "/join", scope_of(p))
assert(ap2_disabled_join.disabled == true, "Engineering AP join button is disabled without ID")
local pressed_disabled = pcall(function()
    t.ui_press(p, ap2_disabled_join.id)
end)
assert(not pressed_disabled, "disabled Engineering AP join button rejects UI press")
assert(net_of(p).online == false, "laptop remains offline without engineering credentials")

-- Prove server-side refusal when `network_join` reaches the server after credentials are dropped.
t.ui_close(p)
t.run_ticks(2)
t.drop(p)
t.run_ticks(2)
t.click(p, 5, 2, assert(t.target_at(p, 5, 2, "id_engineering")))
t.run_ticks(2)
assert(t.hands(p).held == "id_engineering", "engineering ID picked up")
t.use_item(p, assert(t.target_at(p, 4, 2, "laptop")), "secondary")
t.run_ticks(2)
t.ui_press(p, control(p, "/workspace/network"))
t.run_ticks(1)

local ap2_stale, ap2_stale_idx = require_hub(p, "Engineering AP")
assert(
    ap2_stale.available == true and ap2_stale.refusal == nil,
    "Engineering AP is available while holding engineering ID"
)
local ap2_stale_join =
    ui_controls.node(p, "/network/hubs/" .. tostring(ap2_stale_idx) .. "/join", scope_of(p))
assert(ap2_stale_join.disabled ~= true, "Engineering AP join button is enabled while holding ID")
local _ = t.messages(p)
-- Drop the held ID without stepping a sweep tick so the stale enabled button sends `network_join`.
t.drop(p)
assert(t.hands(p).held == nil, "engineering ID dropped before stale network_join click")
t.ui_press(p, ap2_stale_join.id)
t.run_ticks(3)

local refusal_heard = table.concat(t.messages(p), " | ")
assert(
    string.find(refusal_heard, "Access denied", 1, true) ~= nil,
    "server-side network_join without ID emits access_denied refusal, got: " .. refusal_heard
)
assert(net_of(p).online == false, "server-side access_denied refusal leaves laptop offline")
local ap2_refused, _ = require_hub(p, "Engineering AP")
assert(
    ap2_refused.available == false and ap2_refused.refusal == "access_denied",
    "Engineering AP refreshes back to access_denied after server refusal"
)

-- Seat `id_engineering` into the laptop's `card` slot.
t.ui_close(p)
t.run_ticks(2)
t.click(p, 4, 2, assert(t.target_at(p, 4, 2, "id_engineering")))
t.run_ticks(2)
assert(t.hands(p).held == "id_engineering", "engineering ID reclaimed for seating")
t.click(p, 4, 2, assert(t.target_at(p, 4, 2, "laptop")))
t.run_ticks(2)
assert(t.hands(p).held == nil, "engineering ID seated in laptop card slot")
laptop.take(p, 4, 2)
t.use_self(p)
t.run_ticks(2)

assert(
    net_of(p).online == false and net_of(p).auto_discover == false,
    "seating a card does not auto-connect while auto-discover is off"
)
t.ui_press(p, control(p, "/workspace/network"))
t.run_ticks(1)

local ap2_after, ap2_after_idx = require_hub(p, "Engineering AP")
assert(
    ap2_after.available == true and ap2_after.refusal == nil,
    "Engineering AP becomes available once id_engineering is seated"
)
local ap2_enabled_join =
    ui_controls.node(p, "/network/hubs/" .. tostring(ap2_after_idx) .. "/join", scope_of(p))
assert(ap2_enabled_join.disabled ~= true, "Engineering AP join button is enabled with engineering ID")

t.ui_press(p, ap2_enabled_join.id)
assert(
    eventually(function()
        local net = net_of(p)
        return net.online == true and net.parent_mac == ap2_mac
    end, 3),
    "manual join connects laptop to keyed Engineering AP"
)
assert(net_of(p).parent_name == "Engineering AP", "connected parent_name reports Engineering AP")

-- 5. Re-enable Auto-discover -> rejoins nearest AP, then roams to AP2 when walking out of range.
t.ui_press(p, control(p, "/network/disconnect"))
assert(
    eventually(function()
        local net = net_of(p)
        return net.online == false and net.auto_discover == false
    end, 3),
    "disconnecting from Engineering AP drops link"
)

t.ui_press(p, control(p, "/network/auto_discover"))
assert(
    eventually(function()
        local net = net_of(p)
        return net.auto_discover == true and net.online == true and net.parent_mac == ap1_mac
    end, 3),
    "re-enabling auto-discover connects immediately to the nearest available AP"
)

local history_before_roam = #history_of(p)
-- Walk from (4, 2) to (15, 2): distance 11 > 10 from Public AP (4, 1), distance 2 <= 10 from Engineering AP (13, 1).
walk_player(p, "east", 11)
assert(
    eventually(function()
        local net = net_of(p)
        return net.online == true and net.parent_mac == ap2_mac
    end, 5),
    "walking out of Public AP range automatically roams to keyed Engineering AP"
)
assert(net_of(p).parent_name == "Engineering AP", "roamed laptop reports Engineering AP")

-- Verify roaming audit entries record both the Public AP drop and Engineering AP join without duplicate joins.
local function roaming_audit_ready(): boolean
    local entries = history_of(p)
    local saw_disconnect = false
    local saw_join = false
    for idx = history_before_roam + 1, #entries do
        local entry = entries[idx]
        local detail = if type(entry.detail) == "string" then entry.detail else ""
        if entry.action == "network_disconnect" and string.find(detail, ap1_mac, 1, true) ~= nil then
            saw_disconnect = true
        elseif entry.action == "network_join" and string.find(detail, ap2_mac, 1, true) ~= nil then
            saw_join = true
        end
    end
    return saw_disconnect and saw_join
end
assert(
    eventually(roaming_audit_ready, 2),
    "roaming audit history records both Public AP network_disconnect and Engineering AP network_join"
)
local full_history = history_of(p)
for idx = 2, #full_history do
    local prev = full_history[idx - 1]
    local curr = full_history[idx]
    assert(
        not (
            prev.action == "network_join"
            and curr.action == "network_join"
            and prev.detail == curr.detail
        ),
        "audit history contains no duplicate consecutive network_join for the same MAC"
    )
end

-- 6. Powering off releases link, and powering back on auto-reconnects cleanly with Auto-discover intact.
t.ui_press(p, control(p, "/power"))
assert(
    eventually(function()
        return desktop_data(p).powered == false
    end, 2),
    "power button switches laptop off"
)
t.run_seconds(0.4)
assert(desktop_data(p).powered == false, "laptop remains powered off across idle delay")
assert(desktop_data(p).network == nil, "unpowered laptop desktop omits live network snapshot")

t.ui_press(p, control(p, "/power"))
assert(
    eventually(function()
        local data = desktop_data(p)
        if data.powered ~= true or type(data.network) ~= "table" then
            return false
        end
        local net = ui_controls.record(data.network)
        return net.online == true and net.auto_discover == true and net.parent_mac == ap2_mac
    end, 3),
    "powering laptop back on auto-reconnects to Engineering AP with auto-discover preserved"
)

-- 7. Multi-viewer floor laptop isolation: p holding id_engineering vs bystander without it.
t.ui_press(p, control(p, "/workspace/network"))
t.run_ticks(1)
t.ui_press(p, control(p, "/network/disconnect"))
assert(
    eventually(function()
        local net = net_of(p)
        return net.online == false and net.auto_discover == false
    end, 3),
    "disconnecting before floor drop resets link and auto-discover"
)
t.ui_close(p)
t.run_ticks(2)

walk_player(p, "west", 10)
local px, py = t.pos(p)
assert(px == 5 and py == 2, "p moved beside spawn at (5, 2), got (" .. px .. ", " .. py .. ")")
t.drop(p)
t.run_ticks(2)
t.use_item(p, assert(t.target_at(p, 5, 2, "laptop")), "shift_ctrl_secondary")
t.run_ticks(2)
assert(t.hands(p).held == "id_engineering", "ejected engineering ID lands in p's hand")

local bystander = t.join("assistant")
t.run_ticks(2)
assert(t.hands(bystander).held == nil, "bystander joins with no engineering ID")

t.use_item(p, assert(t.target_at(p, 5, 2, "laptop")), "secondary")
t.use_item(bystander, assert(t.target_at(bystander, 5, 2, "laptop")), "secondary")
t.run_ticks(2)
t.ui_press(p, control(p, "/workspace/network"))
t.ui_press(bystander, control(bystander, "/workspace/network"))
t.run_ticks(1)

assert(desktop_data(p).card == false, "engineering ID is held by p, not seated in floor laptop")
assert(desktop_data(bystander).card == false, "bystander also observes unseated card slot")

-- Trigger a shared refresh between network sweeps. A later poll could
-- repair a bad first update before either reader checked the result.
t.run_ticks(2)
t.ui_press(p, control(p, "/network/auto_discover"))
t.run_ticks(1)
local holder_now = require_hub(p, "Engineering AP")
local guest_now = require_hub(bystander, "Engineering AP")
assert(
    net_of(p).auto_discover == true
        and net_of(bystander).auto_discover == true
        and holder_now.available == true
        and guest_now.available == false
        and guest_now.refusal == "access_denied",
    "the first shared refresh preserves both readers' access before the sweep"
)
assert(
    eventually(function()
        local p_net = net_of(p)
        local b_net = net_of(bystander)
        return p_net.online == true
            and p_net.parent_mac == ap1_mac
            and b_net.online == true
            and b_net.parent_mac == ap1_mac
    end, 3),
    "both floor-laptop viewers observe the auto-discovered Public AP link"
)
t.run_seconds(1.5)

local ap2_p, ap2_p_idx = require_hub(p, "Engineering AP")
assert(
    ap2_p.available == true and ap2_p.refusal == nil,
    "p holding id_engineering sees Engineering AP available after sweep"
)
assert(
    ui_controls.node(p, "/network/hubs/" .. tostring(ap2_p_idx) .. "/join", scope_of(p)).disabled
        ~= true,
    "p sees enabled Engineering AP join button"
)

local ap2_b, ap2_b_idx = require_hub(bystander, "Engineering AP")
assert(
    ap2_b.available == false and ap2_b.refusal == "access_denied",
    "bystander without engineering ID keeps access_denied after sweep"
)
assert(
    ui_controls.node(
        bystander,
        "/network/hubs/" .. tostring(ap2_b_idx) .. "/join",
        scope_of(bystander)
    ).disabled == true,
    "bystander sees disabled Engineering AP join button"
)
-- Only the holder's access changes between regular network sweeps.
t.drop(p)
assert(
    eventually(function()
        return require_hub(p, "Engineering AP").refusal == "access_denied"
    end, 3),
    "dropping the ID revokes the holder's access on a routine poll"
)
t.click(p, 5, 2, assert(t.target_at(p, 5, 2, "id_engineering")))
assert(
    eventually(function()
        return require_hub(p, "Engineering AP").available == true
    end, 3),
    "recovering the ID restores the holder's access on the next poll"
)
assert(
    require_hub(bystander, "Engineering AP").refusal == "access_denied"
        and net_of(p).parent_mac == ap1_mac
        and net_of(bystander).parent_mac == ap1_mac,
    "the other reader stays denied and both keep the public connection"
)
assert(#t.ledger_rows("script_error") == 0, "no script errors throughout laptop networking flow")
