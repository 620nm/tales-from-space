local ui_controls = require("@helpers/ui_controls")

local CHANNEL = "station_ai"
local LOCAL_CAMERA = "AI tree camera"
local FOREIGN_CAMERA = "Foreign tree camera"

local MAP = [==[(
    name: "station AI network boundary",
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
                "########################",
                "#G.o..o..o..o..o..o....#",
                "#......................#",
                "#......................#",
                "########################",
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
                (x: 15, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 16, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 17, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 18, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 19, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 20, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 21, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (2, 1, "apn"),
                (7, 1, "station_ai_uplink"),
                (4, 2, "player_spawn"),
                (5, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (18, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (4, 1, "security_camera", { "mount": "north" }),
                (20, 1, "security_camera", { "mount": "north" }),
            ],
            machines: [
                (8, 1, "network_router", { "device_link_1": "network_card" }),
                (16, 1, "network_router", { "device_link_1": "network_card" }),
            ],
            links: [(8, 1, 7, 1), (8, 1, 5, 1), (5, 1, 4, 1), (16, 1, 18, 1), (18, 1, 20, 1)],
            labels: [(4, 1, "AI tree camera"), (20, 1, "Foreign tree camera")],
        ),
    ],
    roof: [
        "........................",
        "........................",
        "........................",
        "........................",
        "........................",
    ],
)]==]

t.world(MAP, 0, "space_station")
local ai = t.join("ai")
assert(assert(t.body(ai)).plan == "station_ai", "the selected AI job admits the station AI body")
local crew = t.join("assistant")
assert(assert(t.body(crew)).plan == "human", "an ordinary crew job keeps its ordinary body")
assert(t.ui(ai, CHANNEL) ~= nil, "the AI role opens its private network panel")
assert(t.ui(crew, CHANNEL) == nil, "an ordinary crew member gets no station AI panel")

t.run_seconds(3)

local function panel_data(player: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, CHANNEL), "authorized panel is open"))
    return ui_controls.record(panel.data)
end

local function device_named(player: number, name: string): ui_controls.Record?
    for _, device in ui_controls.rows(panel_data(player).devices) do
        if device.name == name then
            return device
        end
    end
    return nil
end

t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)
local local_camera = assert(device_named(ai, LOCAL_CAMERA), "the AI can see a camera on its own tree")
local camera_mac = ui_controls.text(local_camera.mac)
assert(device_named(ai, FOREIGN_CAMERA) == nil, "a second router tree is absent from the AI directory")
assert(
    ui_controls.record(assert(t.structure_at(20, 1))).state == "online",
    "the foreign camera is live on its separate router tree"
)
local network_data = panel_data(ai)
assert(
    network_data.count == #ui_controls.rows(network_data.devices),
    "the network tab lists every device in the AI uplink's own tree"
)

t.ui_press(ai, "ai/device/" .. camera_mac)
t.run_ticks(2)
assert(ui_controls.record(panel_data(ai).focus).mac == camera_mac, "the visible camera can be selected")
t.ui_press(ai, "ai/do/watch")
t.run_ticks(2)
assert(panel_data(ai).watching == LOCAL_CAMERA, "watch opens the selected same-tree camera feed")
assert(ui_controls.record(assert(t.structure_at(4, 1))).state == "in_use", "the watched camera enters its live state")

t.ui_press(ai, "ai/stop_watch")
t.run_ticks(2)
assert(panel_data(ai).watching == nil, "the AI can withdraw from a live camera")
assert(ui_controls.record(assert(t.structure_at(4, 1))).state == "online", "withdrawal releases the camera")

t.ui_press(ai, "ai/do/watch")
t.run_ticks(2)
assert(panel_data(ai).watching == LOCAL_CAMERA, "watch has reopened before device loss")
local visible_camera = assert(t.structure_at(4, 1), "the watched camera exists").entity
assert(t.destroy(visible_camera) == nil, "the observed camera is physically removed")
t.run_seconds(2)
assert(device_named(ai, LOCAL_CAMERA) == nil, "a lost device disappears from the selectable directory")
assert(panel_data(ai).watching == nil, "device loss withdraws its live camera feed")
assert(device_named(ai, FOREIGN_CAMERA) == nil, "device loss does not expose the foreign tree")
