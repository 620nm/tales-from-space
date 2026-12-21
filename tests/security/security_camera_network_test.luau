local ui_controls = require("@helpers/ui_controls")

-- Security camera power, auto-connect (without APC hardwiring), whole-network
-- discovery across two access points + router, and maintenance state transitions.
local CONSOLE_CHANNEL = "security_cameras"

t.world(
    [==[(
    name: "security camera network bench",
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
                "#G.o..o....o..o..#",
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
                (4, 2, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "apc", { "device_link_1": "network_card", "mount": "north" }),
                (3, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (14, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (4, 1, "security_camera", { "mount": "north" }),
                (15, 1, "security_camera", { "mount": "north" }),
            ],
            machines: [
                (9, 1, "network_router", { "device_link_1": "network_card" }),
                (4, 3, "security_camera_console"),
            ],
            links: [
                (9, 1, 3, 1),
                (9, 1, 14, 1),
            ],
            items: [
                (5, 2, "screwdriver"),
                (6, 2, "wirecutters"),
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

local function console_data(): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(p, CONSOLE_CHANNEL), "camera console open"))
    return ui_controls.record(panel.data)
end

-- Both cameras power from UOP, auto-connect to their nearest AP (not hardwired to APC),
-- and become discoverable across the router-bridged whole network.
t.run_seconds(3.0)
assert(assert(t.structure_at(4, 1)).state == "online", "west camera is online")
assert(assert(t.structure_at(15, 1)).state == "online", "east camera is online")

t.click(p, 4, 3, assert(t.target_at(p, 4, 3, "security_camera_console")))
t.run_ticks(2)
assert(
    eventually(function()
        return #ui_controls.rows(console_data().cameras or {}) == 2
    end, 6),
    "console discovers both cameras across two APs bridged by router"
)

-- Screwdriver opens the west camera panel and withdraws its feed.
t.move(p, "east")
t.run_ticks(2)
t.click(p, 5, 2, assert(t.target_at(p, 5, 2, "screwdriver")))
t.run_ticks(2)
t.move(p, "west")
t.run_ticks(2)
t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "security_camera")))
t.run_seconds(1.5)
assert(assert(t.structure_at(4, 1)).state == "panel_open", "screwdriver opens camera panel")
assert(
    eventually(function()
        return #ui_controls.rows(console_data().cameras or {}) == 1
    end, 4),
    "panel_open withdraws camera feed"
)

-- Wirecutters deactivate the camera; closing panel keeps it offline.
t.move(p, "east")
t.run_ticks(2)
t.drop(p)
t.run_ticks(2)
t.move(p, "east")
t.run_ticks(2)
t.click(p, 6, 2, assert(t.target_at(p, 6, 2, "wirecutters")))
t.run_ticks(2)
t.move(p, "west")
t.move(p, "west")
t.run_ticks(2)
t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "security_camera")))
t.run_ticks(2)
t.drop(p)
t.run_ticks(2)
t.move(p, "east")
t.run_ticks(2)
t.click(p, 5, 2, assert(t.target_at(p, 5, 2, "screwdriver")))
t.run_ticks(2)
t.move(p, "west")
t.run_ticks(2)
t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "security_camera")))
t.run_seconds(1.5)
assert(assert(t.structure_at(4, 1)).state == "offline", "deactivated camera stays offline when closed")
assert(#ui_controls.rows(console_data().cameras or {}) == 1, "deactivated camera stays withdrawn")
