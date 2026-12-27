local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")
local ui_files = require("@helpers/ui_files")

-- Security and power regressions for laptop apps and remote turbine control:
-- 1. H7: `laptop_apps.parse_uid` rejects values outside `0 ..= u32::MAX` and
--    non-integers before `sim.documents.read` can raise `CallDecodeFault`.
-- 2. H9: ejecting a seated ID card closes unauthorized remote viewers; dropping
--    a held ID or deleting `.app` via native Files blocks subsequent actions
--    and closes the remote window; silicon sessions never overwrite a laptop's
--    `"laptop"` client kind or clear revocation.
-- 3. M2: an unpowered `turbine_computer` refuses both opening and `.app` download.

local CONSOLE_CHANNEL = "turbine"
local REMOTE_CHANNEL = "app.turbine_control"

type LaptopSessionDecision = {
    is_silicon: boolean,
    reachable: boolean,
    revoked: boolean,
    should_touch: boolean,
    client_kind: string,
    auth_kind: string,
    audit_actor_kind: string,
}

type SanitizedReply = {
    silicon: boolean?,
}

type UplinkStatusContext = {
    source_prototype: string?,
    source_online_hub: boolean,
    source_suspended: boolean,
    recipient_online: boolean,
    recipient_suspended: boolean,
    reachable: boolean,
}

-- Pure boundary checks on `laptop_apps.parse_uid` (H7) and
-- `turbine_service` laptop/silicon session policy (H9).
local laptop_apps_mod = t.content_module("laptop_apps")
local parse_uid = laptop_apps_mod.parse_uid :: (unknown) -> number?
assert(parse_uid("0") == 0, "uid 0 is admitted")
assert(parse_uid("-0") == 0, "negative zero normalizes to 0")
assert(parse_uid("4294967295") == 4294967295, "u32::MAX is admitted")
assert(parse_uid("4294967296") == nil, "u32::MAX + 1 is refused")
assert(parse_uid("999999999999") == nil, "large integer is refused")
assert(parse_uid("-1") == nil, "negative integer is refused")
assert(parse_uid("1.5") == nil, "fractional uid is refused")
assert(parse_uid("inf") == nil, "infinity is refused")
assert(parse_uid("nan") == nil, "NaN is refused")
assert(parse_uid("bad") == nil, "non-numeric string is refused")
assert(parse_uid(nil) == nil, "nil is refused")

local service_mod = t.content_module("power/turbine_service")
local hosts_mod = t.content_module("station_ai/hosts")
local is_network_box = hosts_mod.is_network_box :: (string?) -> boolean
local admit_uplink_status = service_mod.admit_uplink_status :: (
    unknown,
    UplinkStatusContext,
    boolean
) -> boolean
local admit_uplink_order = service_mod.admit_uplink_order :: (unknown, UplinkStatusContext) -> boolean
local valid_uplink_order = service_mod.valid_uplink_order :: (unknown) -> boolean
local resolve_laptop_session = service_mod.resolve_laptop_session :: (
    string?,
    boolean,
    boolean
) -> LaptopSessionDecision
local sanitize_reply = service_mod.sanitize_reply :: (unknown) -> SanitizedReply?

assert(is_network_box("access_point"), "access point can host station AI")
assert(is_network_box("apn"), "area power network box can host station AI")
assert(not is_network_box("laptop"), "a laptop is not a network box")

local function uplink_context(
    source_prototype: string?,
    source_online_hub: boolean,
    source_suspended: boolean,
    recipient_online: boolean,
    recipient_suspended: boolean,
    reachable: boolean
): UplinkStatusContext
    return {
        source_prototype = source_prototype,
        source_online_hub = source_online_hub,
        source_suspended = source_suspended,
        recipient_online = recipient_online,
        recipient_suspended = recipient_suspended,
        reachable = reachable,
    }
end

local live_uplink = uplink_context("access_point", true, false, true, false, true)
assert(
    admit_uplink_status({ op = "status" }, live_uplink, true),
    "live same-tree access point may deliver its correlated AI telemetry poll"
)
assert(
    not admit_uplink_status({ op = "status" }, live_uplink, false),
    "a status-shaped request without the active AI telemetry correlation is not an AI poll"
)
assert(
    admit_uplink_status({ op = "status" }, uplink_context("apn", true, false, true, false, true), true),
    "live same-tree area power network box may deliver AI telemetry"
)
assert(
    not admit_uplink_status({ op = "status", actor_kind = "silicon" }, live_uplink, true),
    "claimed silicon metadata cannot authorize the uplink request"
)
assert(
    not admit_uplink_status({ op = "start" }, live_uplink, true),
    "AI telemetry admission refuses turbine operations"
)
assert(
    not admit_uplink_status({ op = "status" }, uplink_context("laptop", true, false, true, false, true), true),
    "a laptop cannot take the network-box telemetry route"
)
assert(
    not admit_uplink_status({ op = "status" }, uplink_context("access_point", false, false, true, false, true), true),
    "offline or non-hub source is refused"
)
assert(
    not admit_uplink_status({ op = "status" }, uplink_context("access_point", true, true, true, false, true), true),
    "suspended source is refused"
)
assert(
    not admit_uplink_status({ op = "status" }, uplink_context("access_point", true, false, false, false, true), true),
    "offline recipient is refused"
)
assert(
    not admit_uplink_status({ op = "status" }, uplink_context("access_point", true, false, true, true, true), true),
    "suspended recipient is refused"
)
assert(
    not admit_uplink_status({ op = "status" }, uplink_context("access_point", true, false, true, false, false), true),
    "source outside the recipient link tree is refused"
)
assert(admit_uplink_order({ op = "start" }, live_uplink), "live network box admits a bare AI start order")
assert(admit_uplink_order({ op = "stop" }, live_uplink), "live network box admits a bare AI stop order")
assert(
    admit_uplink_order({ op = "set_intake", intake = 0.01 }, live_uplink)
        and admit_uplink_order({ op = "set_intake", intake = 1 }, live_uplink),
    "live network box admits intake at both limits"
)
local denied_uplink_orders: { unknown } = {
    { op = "status" },
    { op = "connect" },
    { op = "start", intake = 0.5 },
    { op = "start", actor_kind = "silicon" },
    { op = "stop", privileged = true },
    { op = "set_intake" },
    { op = "set_intake", intake = 0 },
    { op = "set_intake", intake = 1.01 },
    { op = "set_intake", intake = math.huge },
    { op = "set_intake", intake = -math.huge },
    { op = "set_intake", intake = 0 / 0 },
    { op = "set_intake", intake = 0.5, admin = true },
    { op = "start", silicon = true, status = true, history = true, client_mac = "spoof" },
}
for _, payload in denied_uplink_orders do
    assert(not valid_uplink_order(payload), "AI order admission rejects malformed, credential-bearing, or privileged orders")
end
assert(
    not admit_uplink_order({ op = "start" }, uplink_context("laptop", true, false, true, false, true)),
    "a non-network-box sender cannot use AI order admission"
)
assert(
    not admit_uplink_order({ op = "start" }, uplink_context("access_point", true, true, true, false, true)),
    "a suspended AI hub cannot issue orders"
)
assert(
    not admit_uplink_order({ op = "start" }, uplink_context("access_point", true, false, false, false, true)),
    "an offline rotor cannot receive AI orders"
)
assert(
    not admit_uplink_order({ op = "start" }, uplink_context("access_point", true, false, true, false, false)),
    "an AI order outside the same link tree is refused"
)
local user_ok = resolve_laptop_session("user", true, false)
assert(
    not user_ok.is_silicon
        and user_ok.reachable
        and not user_ok.revoked
        and user_ok.should_touch
        and user_ok.client_kind == "laptop"
        and user_ok.auth_kind == "laptop"
        and user_ok.audit_actor_kind == "user",
    "non-revoked same-hub laptop user is admitted as laptop"
)
local user_revoked = resolve_laptop_session("user", true, true)
assert(
    user_revoked.revoked and not user_revoked.should_touch,
    "revoked laptop user is refused and never touched"
)
local user_off_hub = resolve_laptop_session("user", false, false)
assert(not user_off_hub.reachable, "non-silicon laptop user cannot cross hubs")

local silicon_on_laptop = resolve_laptop_session("silicon", false, false)
assert(
    silicon_on_laptop.is_silicon
        and silicon_on_laptop.reachable
        and not silicon_on_laptop.revoked
        and silicon_on_laptop.should_touch
        and silicon_on_laptop.client_kind == "laptop"
        and silicon_on_laptop.auth_kind == "silicon"
        and silicon_on_laptop.audit_actor_kind == "silicon",
    "silicon acting via laptop keeps client_kind='laptop' and silicon auth"
)
local silicon_on_revoked = resolve_laptop_session("silicon", true, true)
assert(
    silicon_on_revoked.is_silicon
        and silicon_on_revoked.reachable
        and not silicon_on_revoked.revoked
        and not silicon_on_revoked.should_touch
        and silicon_on_revoked.client_kind == "laptop",
    "silicon acting via revoked laptop never re-adds it to clients or clears revocation"
)
local silicon_reply = sanitize_reply({
    kind = "turbine.status",
    op = "status",
    ok = false,
    reason = "unreachable",
    silicon = true,
})
assert(silicon_reply ~= nil and silicon_reply.silicon == true, "sanitize_reply retains silicon tag")

t.world(
    [==[(
    name: "turbine remote security",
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
                "############",
                "#Ga....#...#",
                "#..o...#...#",
                "#......#...#",
                "#......#...#",
                "#......#...#",
                "############",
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
                (4, 5, "player_spawn", { "jobs": "medic" }),
                (9, 2, "player_spawn", { "jobs": "engineer" }),
                (2, 1, "apn"),
                (3, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (2, 3, "steam_inlet", "closed", { "dir": "east" }),
                (3, 3, "steam_core", "closed", { "dir": "east" }),
                (4, 3, "steam_exhaust", "closed", { "dir": "east" }),
            ],
            machines: [
                (3, 4, "turbine_computer"),
                (9, 3, "turbine_computer"),
            ],
            links: [(3, 1, 3, 3), (3, 1, 3, 4)],
            items: [
                (4, 4, "laptop"),
                (5, 4, "id_engineering"),
                (9, 2, "laptop"),
            ],
        ),
    ],
    roof: [
        "............",
        "............",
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
local q = t.join("medic")
local u = t.join("engineer")
t.run_seconds(0.5)

type StepDir = "north" | "south" | "east" | "west"

local function walk(actor: number, dir: StepDir, steps: number): ()
    for _ = 1, steps do
        t.move(actor, dir)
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

local function data_of(actor: number, channel: string): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(actor, channel), "window open on " .. channel))
    return ui_controls.record(panel.data)
end

local function control(actor: number, channel: string?, suffix: string): string
    local address = assert(t.ui_document(actor, channel), "document scope open")
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

local function find_app_file(actor: number): ui_controls.Record?
    local desktop = ui_controls.record(assert(t.ui(actor), "laptop desktop is open"))
    for _, file in ui_controls.rows(desktop.files or {}) do
        if file.store == "host" and file.name == "turbine_control" and file.ext == "app" then
            return file
        end
    end
    return nil
end

local function desktop_data(actor: number): ui_controls.Record
    local state = ui_controls.record(assert(t.ui(actor), "laptop desktop is open"))
    local script = if state.script then ui_controls.record(state.script) else state
    return ui_controls.record(script.data)
end

-- M2: Unpowered `turbine_computer` in Room 2 refuses bare-hand open and `.app` download.
local unpowered_console = assert(t.target_at(u, 9, 3, "turbine_computer"))
assert(
    t.field(unpowered_console, "lunatic/tfs:turbine_target") == nil,
    "unpowered turbine_computer stays unlinked"
)
t.click(u, 9, 3, unpowered_console)
t.run_ticks(2)
assert(t.ui(u, CONSOLE_CHANNEL) == nil, "unpowered turbine_computer refuses bare-hand open")

laptop.ready(u, 9, 2)
local _ = t.messages(u)
t.click(u, 9, 3, assert(t.target_at(u, 9, 3, "turbine_computer")))
t.run_ticks(2)
assert(#t.messages(u) > 0, "unpowered turbine_computer sends a refusal on download attempt")
t.use_self(u)
t.run_ticks(2)
assert(find_app_file(u) == nil, "unpowered turbine_computer writes no .app file")
t.ui_close(u)
t.run_ticks(2)

-- Verify the powered console in Room 1 auto-linked to `steam_core` so downloads embed `target_mac`.
t.click(p, 3, 4, assert(t.target_at(p, 3, 4, "turbine_computer")))
t.run_ticks(2)
assert(
    data_of(p, CONSOLE_CHANNEL).linked == true,
    "powered turbine_computer auto-links to steam_core"
)
assert(
    eventually(function()
        return data_of(p, CONSOLE_CHANNEL).connected == true
    end, 5),
    "powered turbine_computer connects to steam_core"
)
t.ui_close(p, CONSOLE_CHANNEL)
t.run_ticks(2)

-- Seat `id_engineering` into the Room 1 laptop, download the app, and join the AP.
t.click(p, 5, 4, assert(t.target_at(p, 5, 4, "id_engineering")))
t.run_ticks(2)
assert(t.hands(p).held == "id_engineering", "p picked up engineering ID")
t.click(p, 4, 4, assert(t.target_at(p, 4, 4, "laptop")))
t.run_ticks(2)
assert(t.hands(p).held == nil, "engineering ID seated in laptop")

laptop.ready(p, 4, 4)
t.click(p, 3, 4, assert(t.target_at(p, 3, 4, "turbine_computer")))
t.run_ticks(2)

t.drop(p)
t.run_ticks(2)

-- Both `p` (assistant) and `q` (medic) open the shared floor laptop; auto-discover
-- joins the keyless AP at (3, 1) without manual unlocking or link_join.
t.use_item(p, assert(t.target_at(p, 4, 4, "laptop")), "secondary")
t.use_item(q, assert(t.target_at(q, 4, 4, "laptop")), "secondary")
t.run_ticks(2)
assert(
    eventually(function()
        local net = desktop_data(p).network
        if type(net) ~= "table" then
            return false
        end
        local rec = ui_controls.record(net)
        return rec.online == true and rec.auto_discover == true
    end, 3),
    "powered laptop auto-discovers the nearby keyless access point"
)
local app_file = assert(find_app_file(p), "downloaded .app file is present")
local app_uid = ui_controls.number(app_file.uid)

t.ui_press(p, control(p, nil, "/app/" .. tostring(app_uid) .. "/launch"))
t.ui_press(q, control(q, nil, "/app/" .. tostring(app_uid) .. "/launch"))
assert(
    eventually(function()
        return t.ui(p, REMOTE_CHANNEL) ~= nil
            and t.ui(q, REMOTE_CHANNEL) ~= nil
            and data_of(p, REMOTE_CHANNEL).connected == true
            and data_of(q, REMOTE_CHANNEL).connected == true
    end, 5),
    "both viewers connect while engineering ID sits in laptop"
)

-- H9.1: Ejecting the seated ID card immediately closes unauthorized viewer `q`.
t.use_item(p, assert(t.target_at(p, 4, 4, "laptop")), "shift_ctrl_secondary")
t.run_ticks(2)
assert(t.hands(p).held == "id_engineering", "ejected engineering ID lands in p's hand")
assert(t.ui(q, REMOTE_CHANNEL) == nil, "unauthorized viewer q's remote window closes on card eject")
assert(t.ui(p, REMOTE_CHANNEL) ~= nil, "p keeps remote window while holding engineering ID")

-- H9.2: Dropping the held ID blocks subsequent actions on p's open window and closes it.
walk(p, "east", 1)
t.drop(p)
t.run_ticks(1)
assert(t.hands(p).held == nil, "p dropped engineering ID on (5, 4)")
if t.ui(p, REMOTE_CHANNEL) ~= nil then
    t.ui_press(p, control(p, REMOTE_CHANNEL, "/toggle_power"))
    t.run_ticks(2)
end
assert(t.ui(p, REMOTE_CHANNEL) == nil, "acting without credentials closes remote window")
assert(assert(t.structure_at(3, 3)).state == "closed", "unauthorized remote act leaves rotor stopped")

-- H9.3: Deleting `.app` via native Files blocks subsequent actions and closes the remote window.
t.click(p, 5, 4, assert(t.target_at(p, 5, 4, "id_engineering")))
t.run_ticks(2)
assert(t.hands(p).held == "id_engineering", "p reclaimed engineering ID")
t.ui_press(p, control(p, nil, "/app/" .. tostring(app_uid) .. "/launch"))
assert(
    eventually(function()
        return t.ui(p, REMOTE_CHANNEL) ~= nil and data_of(p, REMOTE_CHANNEL).connected == true
    end, 5),
    "p relaunches remote app with held engineering ID"
)
ui_files.press(p, { store = "host", uid = app_uid }, "delete")
t.run_ticks(1)
assert(find_app_file(p) == nil, ".app deleted from laptop Files")
if t.ui(p, REMOTE_CHANNEL) ~= nil then
    t.ui_press(p, control(p, REMOTE_CHANNEL, "/toggle_power"))
    t.run_ticks(2)
end
assert(t.ui(p, REMOTE_CHANNEL) == nil, "acting after .app deletion closes remote window")
assert(assert(t.structure_at(3, 3)).state == "closed", "deleted-app remote act leaves rotor stopped")
assert(#t.ledger_rows("script_error") == 0, "zero script errors across remote security checks")
