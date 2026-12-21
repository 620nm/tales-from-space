local ui_controls = require("@helpers/ui_controls")

-- Embedded security camera console: up to 9 panes (10th refused), `online <-> in_use`
-- sprite state transitions, independent per-pane switches, and offline cleanup.
local CONSOLE_CHANNEL = "security_cameras"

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
                (2, 1, "apc", { "device_link_1": "network_card", "mount": "north" }),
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

local function data(): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(p, CONSOLE_CHANNEL), "camera console open"))
    return ui_controls.record(panel.data)
end

local function control(suffix: string): string
    local address = assert(t.ui_document(p, CONSOLE_CHANNEL), "document scope open")
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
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

-- Add panes up to 9; `+ Pane` disables at the cap.
for _ = 1, 8 do
    t.ui_press(p, control("/add-pane"))
    t.run_ticks(1)
end
assert(#ui_controls.rows(data().panes or {}) == 9, "console enforces max 9 panes")
local add_btn = ui_controls.find(p, "/add-pane", assert(t.ui_document(p, CONSOLE_CHANNEL)))
assert(add_btn ~= nil and add_btn.disabled == true, "+ Pane button disables at 9 panes")

local cams = ui_controls.rows(data().cameras or {})
local cam1_mac = ui_controls.text(cams[1].mac)

-- Selecting camera 1 on pane 1 moves it to `in_use`.
t.ui_edit(p, control("/pane/1/select"), cam1_mac)
t.ui_press(p, control("/pane/1/select"), "change")
t.run_ticks(3)
local panes = ui_controls.rows(data().panes or {})
assert(panes[1].mac == cam1_mac and panes[1].online == true, "pane 1 streams camera 1")
assert(
    assert(t.structure_at(4, 1)).state == "in_use" or assert(t.structure_at(7, 1)).state == "in_use",
    "watched camera transitions to in_use"
)

-- Toggling all 5 switches on pane 1 leaves pane 2 defaults untouched.
for _, sw in { "color", "sound", "visible_chat", "inspect", "context_menu" } do
    t.ui_press(p, control("/pane/1/switch/" .. sw))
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

-- Deselecting camera 1 restores its sprite back to `online`.
t.ui_edit(p, control("/pane/1/select"), "")
t.ui_press(p, control("/pane/1/select"), "change")
t.run_ticks(3)
assert(assert(t.structure_at(4, 1)).state == "online", "unwatched west camera returns to online")
assert(assert(t.structure_at(7, 1)).state == "online", "unwatched east camera returns to online")
