local ui_controls = require("@helpers/ui_controls")

-- Embedded security camera console:
-- 1. Pure boundary validation for `set_panes` (valid 1..9, rejects invalid counts & remote_app).
-- 2. Layout presets (`set_panes` 1, 4, 6, 9 panes), `+ Pane` cap at 9, and shrinking
--    closes trailing pane feeds cleanly (`in_use -> online`).
-- 3. Independent per-pane switches and offline/deselect cleanup.
local CONSOLE_CHANNEL = "security_cameras"

local console_mod = t.content_module("security/camera_console")
local parse_set_panes = console_mod.parse_set_panes :: (unknown, string, number) -> number?
assert(parse_set_panes("1", "embedded", 9) == 1, "embedded set_panes admits 1")
assert(parse_set_panes("4", "embedded", 9) == 4, "embedded set_panes admits 4")
assert(parse_set_panes("6", "embedded", 9) == 6, "embedded set_panes admits 6")
assert(parse_set_panes("9", "embedded", 9) == 9, "embedded set_panes admits 9")
assert(parse_set_panes("0", "embedded", 9) == nil, "set_panes rejects 0")
assert(parse_set_panes("-1", "embedded", 9) == nil, "set_panes rejects negative counts")
assert(parse_set_panes("10", "embedded", 9) == nil, "set_panes rejects counts above max_panes")
assert(parse_set_panes("1.5", "embedded", 9) == nil, "set_panes rejects fractional counts")
assert(parse_set_panes("abc", "embedded", 9) == nil, "set_panes rejects non-numeric strings")
assert(parse_set_panes("", "embedded", 9) == nil, "set_panes rejects empty strings")
assert(parse_set_panes(nil, "embedded", 9) == nil, "set_panes rejects nil")
assert(parse_set_panes("4", "remote_app", 1) == nil, "set_panes rejects remote_app mode")
assert(parse_set_panes("1", "remote_app", 1) == nil, "set_panes rejects remote_app even for 1")
assert(parse_set_panes("4", "embedded", 1) == nil, "set_panes rejects max_panes <= 1")

t.world(
    [==[(
    name: "security camera console bench",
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
                (5, 2, "player_spawn", { "jobs": "assistant" }),
                (4, 3, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "apn", { "device_link_1": "network_card", "mount": "north" }),
                (3, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (4, 1, "security_camera", { "mount": "north" }),
                (7, 1, "security_camera", { "mount": "north" }),
            ],
            machines: [
                (5, 3, "security_camera_console"),
            ],
            items: [
                (6, 2, "screwdriver"),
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
local other = t.join("assistant")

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

local function data(reader: number?): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(reader or p, CONSOLE_CHANNEL), "camera console open"))
    return ui_controls.record(panel.data)
end

local function control_for(reader: number, suffix: string): string
    local address = assert(t.ui_document(reader, CONSOLE_CHANNEL), "document scope open")
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

local function control(suffix: string): string
    return control_for(p, suffix)
end

local function in_use_count(): number
    local count = 0
    if assert(t.structure_at(4, 1)).state == "in_use" then
        count += 1
    end
    if assert(t.structure_at(7, 1)).state == "in_use" then
        count += 1
    end
    return count
end

t.run_seconds(3.0)
t.click(p, 5, 3, assert(t.target_at(p, 5, 3, "security_camera_console")))
t.run_ticks(2)

assert(
    eventually(function()
        return #ui_controls.rows(data().cameras or {}) == 2
    end, 6),
    "console discovers both cameras"
)
local view = data()
assert(view.source_mode == "embedded", "console runs in embedded mode")
assert(view.max_panes == 9, "embedded console allows 9 panes")
assert(view.allow_fullscreen == true, "embedded console allows fullscreen")

-- Share a refresh while the readers have different layouts, then lose one reader.
t.click(other, 5, 3, assert(t.target_at(other, 5, 3, "security_camera_console")))
t.run_ticks(2)
assert(#ui_controls.rows(data(other).cameras or {}) == 2, "second reader sees both cameras")
assert(#ui_controls.rows(data(other).panes or {}) == 1, "second reader starts with one pane")

local first_camera_mac = ui_controls.text(ui_controls.rows(data().cameras or {})[1].mac)
local first_pane_id = ui_controls.number(ui_controls.rows(data().panes or {})[1].pane_id)
local other_pane_id = ui_controls.number(ui_controls.rows(data(other).panes or {})[1].pane_id)
local other_select = control_for(other, "/pane/" .. tostring(other_pane_id) .. "/select")
t.ui_edit(other, other_select, first_camera_mac)
t.ui_press(other, other_select, "change")
local first_select = control("/pane/" .. tostring(first_pane_id) .. "/select")
t.ui_edit(p, first_select, first_camera_mac)
t.ui_press(p, first_select, "change")
t.run_ticks(3)
assert(in_use_count() == 1, "both readers can watch the same camera")

t.run_seconds(2.2)
for _, reader in { p, other } do
    local pane = ui_controls.rows(data(reader).panes or {})[1]
    assert(pane.mac == first_camera_mac and pane.online == true, "each reader keeps its live feed")
end

-- Closing one reader's window closes only its feed while the other keeps the camera live.
t.ui_close(p, CONSOLE_CHANNEL)
t.run_ticks(3)
assert(t.ui(p, CONSOLE_CHANNEL) == nil, "the first reader closes its console")
assert(in_use_count() == 1, "the second reader keeps the shared camera in use")
t.click(p, 5, 3, assert(t.target_at(p, 5, 3, "security_camera_console")))
t.run_ticks(3)
local reopened_shared = ui_controls.rows(data().panes or {})[1]
local other_shared = ui_controls.rows(data(other).panes or {})[1]
assert(
    reopened_shared.mac == nil and reopened_shared.online == false,
    "reopening clears the first reader's closed camera lane"
)
assert(
    other_shared.mac == first_camera_mac and other_shared.online == true,
    "the second reader keeps its shared camera feed"
)
assert(in_use_count() == 1, "the remaining shared feed keeps the camera in use")
local other_shared_id = ui_controls.number(other_shared.pane_id)
t.ui_press(other, control_for(other, "/pane/" .. tostring(other_shared_id) .. "/switch/color"))
t.run_ticks(2)
local other_after_reopen = ui_controls.rows(data(other).panes or {})[1]
assert(
    other_after_reopen.mac == first_camera_mac
        and other_after_reopen.online == true
        and other_after_reopen.color == false,
    "the second reader's feed still accepts switch updates"
)
local reopened_shared_id = ui_controls.number(reopened_shared.pane_id)
t.ui_edit(p, control("/pane/" .. tostring(reopened_shared_id) .. "/select"), first_camera_mac)
t.ui_press(p, control("/pane/" .. tostring(reopened_shared_id) .. "/select"), "change")
t.run_ticks(3)
local reselected = ui_controls.rows(data().panes or {})[1]
assert(
    reselected.mac == first_camera_mac and reselected.online == true,
    "the reopened reader can watch the shared camera again"
)
assert(in_use_count() == 1, "both reader feeds share the same camera")
local second_camera_mac = ui_controls.text(ui_controls.rows(data().cameras or {})[2].mac)
t.ui_edit(p, control("/pane/" .. tostring(reopened_shared_id) .. "/select"), second_camera_mac)
t.ui_press(p, control("/pane/" .. tostring(reopened_shared_id) .. "/select"), "change")
t.run_ticks(3)
local swapped_pane = ui_controls.rows(data().panes or {})[1]
local shared_pane = ui_controls.rows(data(other).panes or {})[1]
assert(
    swapped_pane.mac == second_camera_mac and swapped_pane.online == true,
    "the reopened reader can switch its own console pane"
)
assert(
    shared_pane.mac == first_camera_mac and shared_pane.online == true,
    "switching readers leaves the other console pane on its camera"
)
assert(in_use_count() == 2, "the two reader-scoped feeds keep both cameras in use")
t.ui_edit(p, control("/pane/" .. tostring(reopened_shared_id) .. "/select"), first_camera_mac)
t.ui_press(p, control("/pane/" .. tostring(reopened_shared_id) .. "/select"), "change")
t.run_ticks(3)
local returned = ui_controls.rows(data().panes or {})[1]
assert(returned.mac == first_camera_mac and returned.online == true, "the same pane returns to camera 1")
assert(in_use_count() == 1, "switching back restores the shared-camera watcher count")

-- Layout presets drive `set_panes` for 4, 6, and 9 panes.
t.ui_press(p, control("/layout/2x2"))
t.run_ticks(2)
assert(#ui_controls.rows(data().panes or {}) == 4, "2x2 preset sets 4 panes")
t.run_seconds(2.2)
assert(#ui_controls.rows(data(other).panes or {}) == 1, "refresh keeps the second reader's layout")
for _ = 1, 3 do
    t.move(other, "west")
    t.run_ticks(6)
end
t.run_seconds(2.4)
assert(t.ui(other, CONSOLE_CHANNEL) == nil, "out-of-reach reader loses the console")
assert(#ui_controls.rows(data().panes or {}) == 4, "remaining reader keeps the 2x2 layout")

t.ui_press(p, control("/layout/3x2"))
t.run_ticks(2)
assert(#ui_controls.rows(data().panes or {}) == 6, "3x2 preset sets 6 panes")

t.ui_press(p, control("/layout/3x3"))
t.run_ticks(2)
assert(#ui_controls.rows(data().panes or {}) == 9, "3x3 preset sets 9 panes")
local add_btn = ui_controls.find(p, "/add-pane", assert(t.ui_document(p, CONSOLE_CHANNEL)))
assert(add_btn ~= nil and add_btn.disabled == true, "+ Pane button disables at 9 panes")

local cams = ui_controls.rows(data().cameras or {})
local cam1_mac = ui_controls.text(cams[1].mac)
local cam2_mac = ui_controls.text(cams[2].mac)
local panes9 = ui_controls.rows(data().panes or {})
local pane1_id = ui_controls.number(panes9[1].pane_id)
local pane4_id = ui_controls.number(panes9[4].pane_id)
local pane9_id = ui_controls.number(panes9[9].pane_id)

-- Stream camera 1 on pane 1 and camera 2 on trailing pane 9.
t.ui_edit(p, control("/pane/" .. tostring(pane1_id) .. "/select"), cam1_mac)
t.ui_press(p, control("/pane/" .. tostring(pane1_id) .. "/select"), "change")
t.run_ticks(2)
t.ui_edit(p, control("/pane/" .. tostring(pane9_id) .. "/select"), cam2_mac)
t.ui_press(p, control("/pane/" .. tostring(pane9_id) .. "/select"), "change")
t.run_ticks(3)
assert(in_use_count() == 2, "both watched cameras transition to in_use")

-- Shrinking 9 -> 4 via 2x2 closes trailing pane 9's feed while preserving pane 1.
t.ui_press(p, control("/layout/2x2"))
t.run_ticks(3)
local panes4 = ui_controls.rows(data().panes or {})
assert(#panes4 == 4, "shrinking via 2x2 leaves 4 panes")
assert(panes4[1].mac == cam1_mac and panes4[1].online == true, "pane 1 keeps streaming camera 1")
assert(in_use_count() == 1, "shrinking 9 -> 4 closes trailing pane 9's feed cleanly")

-- Stream camera 2 on trailing pane 4, then shrink 4 -> 1 via 1x1.
t.ui_edit(p, control("/pane/" .. tostring(pane4_id) .. "/select"), cam2_mac)
t.ui_press(p, control("/pane/" .. tostring(pane4_id) .. "/select"), "change")
t.run_ticks(3)
assert(in_use_count() == 2, "camera 2 returns to in_use on pane 4")

t.ui_press(p, control("/layout/1x1"))
t.run_ticks(3)
local panes1 = ui_controls.rows(data().panes or {})
assert(#panes1 == 1, "1x1 preset shrinks to 1 pane")
assert(panes1[1].mac == cam1_mac and panes1[1].online == true, "pane 1 remains live after 1x1 shrink")
assert(in_use_count() == 1, "shrinking 4 -> 1 closes trailing pane 4's feed cleanly")

-- Audit history records `set_panes` entries for 4, 6, 9, and 1.
local seen_set_panes: { [string]: boolean } = {}
for _, entry in ui_controls.rows(data().history or {}) do
    local detail = entry.detail
    if entry.action == "set_panes" and type(detail) == "string" then
        seen_set_panes[detail] = true
    end
end
assert(
    seen_set_panes["4"] and seen_set_panes["6"] and seen_set_panes["9"] and seen_set_panes["1"],
    "audit history records set_panes for 1, 4, 6, and 9"
)

-- Add a second pane and verify toggling all 5 switches on pane 1 leaves pane 2 defaults untouched.
t.ui_press(p, control("/add-pane"))
t.run_ticks(1)
assert(#ui_controls.rows(data().panes or {}) == 2, "+ Pane adds a second pane")
for _, sw in { "color", "sound", "visible_chat", "inspect", "context_menu" } do
    t.ui_press(p, control("/pane/" .. tostring(pane1_id) .. "/switch/" .. sw))
    t.run_ticks(1)
end
local updated = ui_controls.rows(data().panes or {})
assert(updated[1].color == false, "pane 1 color toggled off")
assert(updated[1].sound == true, "pane 1 sound toggled on")
assert(updated[1].visible_chat == false, "pane 1 visible_chat toggled off")
assert(updated[1].inspect == false, "pane 1 inspect toggled off")
assert(updated[1].context_menu == false, "pane 1 context_menu toggled off")
assert(updated[2].color == true, "pane 2 color unaffected")
assert(updated[2].sound == false, "pane 2 sound unaffected")
assert(updated[2].visible_chat == true, "pane 2 visible_chat unaffected")
assert(updated[2].inspect == true, "pane 2 inspect unaffected")
assert(updated[2].context_menu == true, "pane 2 context_menu unaffected")

-- Deselecting camera 1 restores both cameras back to `online`.
t.ui_edit(p, control("/pane/" .. tostring(pane1_id) .. "/select"), "")
t.ui_press(p, control("/pane/" .. tostring(pane1_id) .. "/select"), "change")
t.run_ticks(3)
assert(assert(t.structure_at(4, 1)).state == "online", "unwatched west camera returns to online")
assert(assert(t.structure_at(7, 1)).state == "online", "unwatched east camera returns to online")

-- The engine closes a feed with its window. Reopened before the console's next
-- sweep, the pane must not claim that dead feed, and must open a new one.
t.ui_edit(p, control("/pane/" .. tostring(pane1_id) .. "/select"), cam1_mac)
t.ui_press(p, control("/pane/" .. tostring(pane1_id) .. "/select"), "change")
t.run_ticks(3)
assert(in_use_count() == 1, "camera 1 streams again")
t.ui_close(p, CONSOLE_CHANNEL)
t.run_ticks(3)
t.click(p, 5, 3, assert(t.target_at(p, 5, 3, "security_camera_console")))
t.run_ticks(3)
local reopened = ui_controls.rows(data().panes or {})[1]
assert(reopened.mac == nil and reopened.online == false, "a reopened pane drops its closed feed")
assert(in_use_count() == 0, "the closed feed releases its camera")
local reopened_id = ui_controls.number(reopened.pane_id)
t.ui_edit(p, control("/pane/" .. tostring(reopened_id) .. "/select"), cam2_mac)
t.ui_press(p, control("/pane/" .. tostring(reopened_id) .. "/select"), "change")
t.run_ticks(3)
local restarted = ui_controls.rows(data().panes or {})[1]
assert(restarted.mac == cam2_mac and restarted.online == true, "the pane opens a new feed")
assert(in_use_count() == 1, "the new feed watches its camera")
for _, row in ui_controls.rows(data().clients or {}) do
    assert(row.user_name == nil, "the console names nobody at its own keyboard")
end

-- A console that loses power goes blank instead of showing its last picture.
assert(t.destroy(assert(t.structure_at(2, 1)).entity) == nil, "the room loses its power box")
t.run_seconds(5)
assert(t.ui(p, CONSOLE_CHANNEL) == nil, "a dark console closes its window")
assert(#t.ledger_rows("script_error") == 0, "no script errors throughout console spec")
