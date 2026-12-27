local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")

-- Laptop `android.app` remote-control lifecycle:
-- 1. Clicking a held powered laptop onto an `android_shell` downloads
--    `android.app` into the laptop's FileStore and exposes it in `apps`.
-- 2. Launching `android.app` switches the laptop desktop view to
--    `active_app.app == "android"` with a target-scoped `camera_key`
--    (`android_<shell_id>`) and offers the `close_app` action.
-- 3. Pressing `close_app` disconnects and clears `active_app`.
-- 4. Powering off, closing the lid, or closing the laptop UI window ends
--    remote control and clears `active_app`.
-- 5. A second player trying to launch `android.app` on an occupied laptop is
--    refused without disturbing the active controller's session.
-- 6. The same player launching `android.app` on a second laptop for the same
--    shell clears the first laptop and keeps the second laptop active after
--    the queued `"replaced"` `control.remote.ended` event fires.
-- 7. Boarding a Ripley ends the android session and frees the laptop.

local ACTIVE_APP_FIELD = "lunatic/tfs:laptop_active_app"
local OWNER_FIELD = "lunatic/tfs:laptop_remote_owner"
local SHELL_ID_FIELD = "lunatic/tfs:android_shell_id"
local LINK_REFUSED_TEXT = "Could not establish remote link."

t.world(
    [==[(
    name: "android remote control",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "#......#",
                "#......#",
                "########",
            ],
            structures: [
                (3, 3, "player_spawn", { "jobs": "assistant" }),
                (4, 3, "player_spawn", { "jobs": "engineer" }),
            ],
            mobs: [
                (3, 2, "android_shell"),
                (4, 2, "ripley_mki"),
            ],
            items: [
                (3, 3, "laptop"),
                (2, 3, "laptop"),
            ],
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

local p, q = t.join("assistant"), t.join("engineer")
t.run_seconds(0.5)

local function scope_of(player: number): ui_controls.Scope
    return assert(t.ui_document(player), "laptop document scope open")
end

local function control(player: number, suffix: string): string
    local address = scope_of(player)
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

local function desktop(player: number): ui_controls.Record
    return ui_controls.record(assert(t.ui(player), "laptop desktop is open"))
end

local function desktop_script(player: number): ui_controls.Record
    local state = desktop(player)
    return if state.script then ui_controls.record(state.script) else state
end

local function desktop_data(player: number): ui_controls.Record
    return ui_controls.record(desktop_script(player).data)
end

local function has_action(player: number, id: string): boolean
    local actions = desktop_script(player).actions
    if type(actions) ~= "table" then
        return false
    end
    for _, row in actions :: { unknown } do
        local record = ui_controls.record(row)
        if record.id == id then
            return true
        end
    end
    return false
end

local function find_android_app(player: number): ui_controls.Record?
    local raw = desktop_data(player).apps
    if type(raw) ~= "table" then
        return nil
    end
    for _, row in ui_controls.rows(raw) do
        if row.app_id == "android" and row.name == "android" and row.sprite == "android_app" then
            return row
        end
    end
    return nil
end

local function find_android_file(player: number): ui_controls.Record?
    local raw = desktop(player).files
    if type(raw) ~= "table" then
        return nil
    end
    for _, file in ui_controls.rows(raw) do
        if file.store == "host" and file.name == "android" and file.ext == "app" then
            return file
        end
    end
    return nil
end

local function assert_active_android(player: number, expected_key: string, shell_id: string): ()
    local raw_active = desktop_data(player).active_app
    assert(raw_active ~= nil, "desktop view exposes active_app")
    local active = ui_controls.record(raw_active)
    assert(active.app == "android", "active_app.app is android")
    assert(
        active.camera_key == expected_key,
        "active_app.camera_key matches target-scoped key " .. expected_key
    )
    assert(active.target_id == shell_id, "active_app.target_id matches shell ID")
    assert(has_action(player, "close_app"), "desktop offers close_app while android app is active")
end

local function assert_inactive(player: number, context: string): ()
    assert(desktop_data(player).active_app == nil, "desktop view has no active_app (" .. context .. ")")
    assert(not has_action(player, "close_app"), "desktop omits close_app when inactive (" .. context .. ")")
end

local function active_hand_site(player: number): SpecItemSite
    local active = t.hands(player).active
    return {
        Seat = {
            owner = { root = "Body", path = {} },
            seat = if active == 1 then "left_grasper" else "right_grasper",
            at = { Index = 0 },
        },
    }
end

local function launch_android(
    player: number,
    uid: number,
    expected_key: string,
    shell_id: string
): ()
    t.ui_press(player, control(player, "/app/" .. tostring(uid) .. "/launch"))
    t.run_ticks(2)
    assert_active_android(player, expected_key, shell_id)
end

-- 1. Ready laptop 1 and click the android shell to download `android.app`.
laptop.ready(p, 3, 3)
local shell = assert(t.target_at(p, 3, 2, "name:android shell"), "android shell is in reach")
t.click(p, 3, 2, shell)
t.run_ticks(2)

local raw_shell_id = t.field(shell, SHELL_ID_FIELD)
assert(type(raw_shell_id) == "string" and raw_shell_id ~= "", "shell has assigned ID")
local shell_id = raw_shell_id :: string
local expected_camera_key = "android_" .. shell_id
assert(#expected_camera_key <= 32, "camera_key stays within 32 characters")

t.use_self(p)
t.run_ticks(2)
assert(find_android_file(p) ~= nil, "android.app is written to the laptop FileStore")
local app_row = assert(find_android_app(p), "apps list exposes android.app")
local app_uid = ui_controls.number(app_row.uid)
assert_inactive(p, "initial")

-- 2. Launch `android.app` and verify `active_app` and `close_app`.
launch_android(p, app_uid, expected_camera_key, shell_id)

-- 3. Disconnect via `close_app` and confirm return to the normal desktop.
t.ui_press(p, control(p, "/close_app"))
t.run_ticks(2)
assert_inactive(p, "after close_app")

-- 4. Re-launch and power off: remote control ends and `active_app` clears.
launch_android(p, app_uid, expected_camera_key, shell_id)
t.ui_press(p, control(p, "/power"))
t.run_ticks(2)
assert_inactive(p, "after power off")
t.ui_press(p, control(p, "/power"))
t.run_ticks(2)
assert_inactive(p, "after power on")

-- 5. Re-launch and close the lid: remote control ends and `active_app` clears.
launch_android(p, app_uid, expected_camera_key, shell_id)
t.use_item_site(p, active_hand_site(p), "alt_primary")
t.run_ticks(2)
assert(t.ui(p) == nil, "closing lid closes laptop window")
for _ = 1, 2 do
    t.use_self(p)
    t.run_ticks(2)
end
assert_inactive(p, "after close lid")

-- 6. Re-launch and close the UI window: custody loss ends remote control.
launch_android(p, app_uid, expected_camera_key, shell_id)
t.ui_close(p)
t.run_ticks(2)
t.use_self(p)
t.run_ticks(2)
assert_inactive(p, "after ui_close")

-- 7. Place laptop 1 on the floor and ready laptop 2 for the same shell.
t.ui_close(p)
t.run_ticks(2)
t.drop(p)
t.run_ticks(2)
local laptop1_ground = assert(t.target_at(p, 3, 3, "laptop"), "laptop 1 is back on the floor")

laptop.ready(p, 2, 3)
local shell_for_two = assert(t.target_at(p, 3, 2, "name:android shell"), "android shell is in reach")
t.click(p, 3, 2, shell_for_two)
t.run_ticks(2)
t.use_self(p)
t.run_ticks(2)
local app2_row = assert(find_android_app(p), "laptop 2 exposes android.app")
local app2_uid = ui_controls.number(app2_row.uid)
t.ui_close(p)
t.run_ticks(2)
t.swap_hands(p)

-- Open laptop 1 from the floor for both players and start p's session.
t.use_item(p, laptop1_ground, "secondary")
t.run_ticks(2)
local laptop1_q = assert(t.target_at(q, 3, 3, "laptop"), "second player sees laptop 1")
t.use_item(q, laptop1_q, "secondary")
t.run_ticks(2)
launch_android(p, app_uid, expected_camera_key, shell_id)
local laptop1_doc = scope_of(p)
local owner_before = t.field(laptop1_ground, OWNER_FIELD)
assert(type(owner_before) == "string" and owner_before ~= "", "laptop 1 records active owner")
assert_active_android(q, expected_camera_key, shell_id)

-- 8. Second player cannot steal or disconnect occupied laptop 1; player 1 stays bound.
assert(
    ui_controls.find(q, "/app/" .. tostring(app_uid) .. "/launch", scope_of(q)) == nil,
    "occupied laptop hides desktop launcher while android app is active"
)
local _ = t.messages(q)
t.ui_press(q, control(q, "/close_app"))
t.run_ticks(2)
local q_heard = table.concat(t.messages(q), " | ")
assert(
    string.find(q_heard, LINK_REFUSED_TEXT, 1, true) ~= nil,
    "second player gets refusal message, got: " .. q_heard
)
assert(t.field(laptop1_ground, ACTIVE_APP_FIELD) == "android", "laptop 1 stays active")
assert(t.field(laptop1_ground, OWNER_FIELD) == owner_before, "laptop 1 keeps player 1 as owner")
assert_active_android(p, expected_camera_key, shell_id)
assert_active_android(q, expected_camera_key, shell_id)

-- 9. Same player switches from laptop 1 to laptop 2 for the same shell.
t.swap_hands(p)
t.use_self(p)
t.run_ticks(2)
assert(scope_of(p).document ~= laptop1_doc.document, "laptop 2 desktop is focused")
launch_android(p, app2_uid, expected_camera_key, shell_id)
t.run_ticks(4)
assert(
    t.field(laptop1_ground, ACTIVE_APP_FIELD) == nil,
    "laptop 1 active_app clears on replacement"
)
assert(t.field(laptop1_ground, OWNER_FIELD) == nil, "laptop 1 owner clears on replacement")
assert_inactive(q, "laptop 1 cleared on switch")
assert_active_android(p, expected_camera_key, shell_id)

-- Confirm laptop 2 still owns the live session by disconnecting cleanly.
local _ = t.messages(p)
t.ui_press(p, control(p, "/close_app"))
t.run_ticks(2)
assert_inactive(p, "after laptop 2 close_app")
local p_heard = table.concat(t.messages(p), " | ")
assert(
    string.find(p_heard, "Remote link to ", 1, true) ~= nil,
    "laptop 2 disconnects the active session cleanly, got: " .. p_heard
)

-- 10. The operator boards a Ripley with the android still under control. The
-- cockpit takes the link, so somebody else can use the laptop.
t.ui_close(p)
t.drop(p)
t.run_ticks(2)
t.use_item(p, laptop1_ground, "secondary")
t.run_ticks(2)
launch_android(p, app_uid, expected_camera_key, shell_id)
t.click(p, 4, 2, (assert(t.target_at(p, 4, 2, 'name:APLU MK-I "Ripley"'), "the ripley is in reach")))
t.run_seconds(2)
assert(t.ui(p, "cockpit") ~= nil and t.remote(p) ~= nil, "the operator pilots the ripley")
assert(t.field(laptop1_ground, OWNER_FIELD) == nil, "the laptop has no owner left")
launch_android(q, app_uid, expected_camera_key, shell_id)

assert(#t.ledger_rows("script_error") == 0, "no script errors during android remote control")
