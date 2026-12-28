local ui_controls = require("@helpers/ui_controls")

-- Security camera networking and layering:
-- 1. Wireless cameras (no cable underfoot, powered via UOP) and consoles join
--    keyed department APs (`unkeyed_classes`) and discover cameras across two
--    keyed department APs bridged by a router, then respond to maintenance
--    panel/wirecutter transitions.
-- 2. Wireless cameras and consoles prefer a farther rooted AP over a closer
--    unrooted standalone AP, and wall-mounted cameras render above machines
--    (`visual_layer = "overhead_entities"`).
-- 3. When a farther AP becomes rooted under a router at runtime, wireless
--    cameras and closed consoles automatically re-home from the closer unrooted
--    AP without oscillating.
-- 4. A camera without power still opens for maintenance.
-- 5. A camera on a bare power cable tile (no UOP in reach, no AP) powers
--    directly from the cable (`tap = true`) and hardwires to the APN feeding
--    that cable (`auto_join = "tap"`), becoming live and viewable on a console.
local CONSOLE_CHANNEL = "security_cameras"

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

local function console_data(player: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, CONSOLE_CHANNEL), "camera console open"))
    return ui_controls.record(panel.data)
end

local function network_of(player: number): ui_controls.Record
    return ui_controls.record(assert(console_data(player).network, "console exposes network snapshot"))
end

local function hub_by_name(player: number, name: string): ui_controls.Record?
    for _, hub in ui_controls.rows(network_of(player).hubs or {}) do
        if hub.name == name then
            return hub
        end
    end
    return nil
end

local function drawn_beneath(
    viewer: number,
    x: number,
    y: number,
    lower: string,
    upper: string
): boolean
    local low: number?, high: number? = nil, nil
    for index, name in t.drawn_at(viewer, x, y) do
        if name == lower and low == nil then
            low = index
        elseif name == upper then
            high = index
        end
    end
    return low ~= nil and high ~= nil and low < high
end

local function drawn(viewer: number, x: number, y: number): string
    return table.concat(t.drawn_at(viewer, x, y), " < ")
end

local function walk_to(player: number, target_x: number, target_y: number): ()
    for _ = 1, 20 do
        local x, y = t.pos(player)
        if x == target_x and y == target_y then
            return
        end
        if x ~= target_x then
            t.move(player, if x < target_x then "east" else "west")
        else
            t.move(player, if y < target_y then "south" else "north")
        end
        t.run_ticks(4)
    end
    local fx, fy = t.pos(player)
    assert(
        fx == target_x and fy == target_y,
        "expected player at (" .. target_x .. ", " .. target_y .. "), got (" .. fx .. ", " .. fy .. ")"
    )
end

-- ---------------------------------------------------------------
-- 1. Keyed department APs bridged by a router + maintenance transitions.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "security camera keyed department network bench",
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
                "#G...o..o...o....#",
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
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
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
                (2, 1, "apn", { "device_link_1": "network_card", "mount": "north" }),
                (3, 1, "access_point", { "device_link_1": "network_card", "access": "station.security", "mount": "north" }),
                (14, 1, "access_point", { "device_link_1": "network_card", "access": "station.engineering", "mount": "north" }),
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
            labels: [
                (3, 1, "Security AP"),
                (14, 1, "Engineering AP"),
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

-- Cameras and console join keyed department APs without carrying keys and
-- discover each other across both APs bridged by the router.
t.run_seconds(3.0)
assert(assert(t.structure_at(4, 1)).state == "online", "west camera is online")
assert(assert(t.structure_at(15, 1)).state == "online", "east camera is online")

t.click(p, 4, 3, assert(t.target_at(p, 4, 3, "security_camera_console")))
t.run_ticks(2)
assert(
    eventually(function()
        return network_of(p).parent_name == "Security AP"
            and #ui_controls.rows(console_data(p).cameras or {}) == 2
    end, 6),
    "console joins keyed Security AP and discovers both cameras across keyed APs + router"
)
local cameras = ui_controls.rows(console_data(p).cameras or {})
local first_mac = ui_controls.text(cameras[1].mac)
local second_mac = ui_controls.text(cameras[2].mac)
assert(first_mac < second_mac, "duplicate camera labels sort by MAC")
assert(
    ui_controls.text(cameras[1].name) == "security camera [" .. first_mac .. "]"
        and ui_controls.text(cameras[2].name) == "security camera [" .. second_mac .. "]",
    "duplicate camera labels retain their MAC suffixes"
)
local sec_ap = assert(hub_by_name(p, "Security AP"), "Security AP listed in console network")
assert(sec_ap.rooted == true and sec_ap.connected == true, "Security AP reports rooted and connected")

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
        return #ui_controls.rows(console_data(p).cameras or {}) == 1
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
assert(#ui_controls.rows(console_data(p).cameras or {}) == 1, "deactivated camera stays withdrawn")
assert(#t.ledger_rows("script_error") == 0, "no script errors in keyed department AP bench")

-- ---------------------------------------------------------------
-- 2. Rooted AP preferred over closer unrooted standalone AP +
--    overhead visual layer (`overhead_entities`) above machines.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "security camera rooted preference and layer bench",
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
                "#G.o..o..o..o..#",
                "#..............#",
                "#..............#",
                "#..............#",
                "################",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 12, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 12, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 13, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 13, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (5, 2, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "apn", { "device_link_1": "network_card", "mount": "north" }),
                (13, 1, "apn", { "device_link_1": "network_card", "mount": "north" }),
                (5, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (8, 1, "access_point", { "device_link_1": "network_card", "access": "station.security", "mount": "north" }),
                (4, 1, "security_camera", { "mount": "north" }),
                (11, 1, "security_camera", { "mount": "north" }),
            ],
            machines: [
                (10, 1, "network_router", { "device_link_1": "network_card" }),
                (5, 3, "security_camera_console"),
                (4, 1, "tool_vendor"),
            ],
            links: [
                (10, 1, 8, 1),
            ],
            labels: [
                (5, 1, "Standalone AP"),
                (8, 1, "Rooted Security AP"),
            ],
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
)]==],
    0
)

local p2 = t.join("assistant")
t.run_seconds(3.0)

-- Wall-mounted security camera draws above machines sharing its tile (`overhead_entities`).
assert(
    drawn_beneath(p2, 4, 1, "YouTool vending machine", "security camera"),
    "security camera draws above machine on the same tile: " .. drawn(p2, 4, 1)
)

-- Both west camera (dist 1 to Standalone vs 4 to Rooted) and console (dist 2 vs 3)
-- choose the farther rooted keyed AP over the closer unrooted standalone AP.
t.click(p2, 5, 3, assert(t.target_at(p2, 5, 3, "security_camera_console")))
t.run_ticks(2)
assert(
    eventually(function()
        return network_of(p2).parent_name == "Rooted Security AP"
            and #ui_controls.rows(console_data(p2).cameras or {}) == 2
    end, 6),
    "camera and console prefer farther rooted AP over closer unrooted standalone AP"
)
local rooted_row = assert(hub_by_name(p2, "Rooted Security AP"), "Rooted Security AP listed")
local standalone_row = assert(hub_by_name(p2, "Standalone AP"), "Standalone AP listed")
assert(rooted_row.rooted == true and rooted_row.connected == true, "Rooted Security AP is rooted and connected")
assert(standalone_row.rooted == false and standalone_row.connected == false, "Standalone AP is unrooted and not connected")

-- Manual join onto the unrooted Standalone AP disables auto-discover so it
-- sticks even while the rooted AP stays in range.
local standalone_idx: number? = nil
for i, hub in ui_controls.rows(network_of(p2).hubs or {}) do
    if hub.name == "Standalone AP" then
        standalone_idx = i - 1
        break
    end
end
local join_idx = assert(standalone_idx, "Standalone AP index present")
local console_scope = assert(t.ui_document(p2, CONSOLE_CHANNEL), "console document scope")
local doc_prefix = "doc/" .. console_scope.document .. "/" .. console_scope.generation
t.ui_press(p2, doc_prefix .. "/tab/network")
t.tick()
t.ui_press(p2, doc_prefix .. "/network/hubs/" .. tostring(join_idx) .. "/join")
assert(
    eventually(function()
        local net = network_of(p2)
        return net.parent_name == "Standalone AP" and net.auto_discover == false
    end, 3),
    "manual join onto unrooted Standalone AP sticks and disables auto-discover"
)
t.run_seconds(2.5)
assert(
    network_of(p2).parent_name == "Standalone AP"
        and network_of(p2).auto_discover == false,
    "manual join onto unrooted Standalone AP is not overridden by rooted AP sweep"
)
assert(#t.ledger_rows("script_error") == 0, "no script errors in rooted preference bench")

-- ---------------------------------------------------------------
-- 3. Dynamic re-homing: cameras and closed consoles migrate from a
--    closer unrooted AP when a farther AP joins a router.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "security camera dynamic re-home bench",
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
                "#G.o..o..o..o..#",
                "#..............#",
                "#..............#",
                "#..............#",
                "################",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 12, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 12, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 13, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 13, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (5, 2, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "apn", { "device_link_1": "network_card", "mount": "north" }),
                (13, 1, "apn", { "device_link_1": "network_card", "mount": "north" }),
                (5, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (8, 1, "access_point", { "device_link_1": "network_card", "access": "station.security", "mount": "north" }),
                (4, 1, "security_camera", { "mount": "north" }),
                (11, 1, "security_camera", { "mount": "north" }),
            ],
            machines: [
                (10, 1, "network_router", { "device_link_1": "network_card" }),
                (5, 3, "security_camera_console"),
            ],
            labels: [
                (5, 1, "Standalone AP"),
                (8, 1, "Department AP"),
            ],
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
)]==],
    0
)

local p3 = t.join("assistant")
t.run_seconds(3.0)

-- Initially both APs are unrooted: console and west camera join closer Standalone AP.
t.click(p3, 5, 3, assert(t.target_at(p3, 5, 3, "security_camera_console")))
t.run_ticks(2)
assert(
    eventually(function()
        return network_of(p3).parent_name == "Standalone AP"
            and #ui_controls.rows(console_data(p3).cameras or {}) == 1
    end, 6),
    "console and west camera start on closer unrooted Standalone AP"
)
local dept_before = assert(hub_by_name(p3, "Department AP"), "Department AP listed in range")
assert(dept_before.rooted == false and dept_before.available == true, "Department AP starts unrooted and available")
local dept_mac = ui_controls.text(dept_before.mac)
t.ui_close(p3, CONSOLE_CHANNEL)
t.run_ticks(2)

-- Link Department AP to the router while the console window is closed.
walk_to(p3, 10, 2)
t.click(p3, 10, 1, assert(t.target_at(p3, 10, 1, "network_router")))
t.tick()
ui_controls.toggle(p3, "link_lock")
t.tick()
ui_controls.toggle(p3, "link_join", dept_mac)
t.tick()
t.ui_close(p3)
t.run_seconds(0.5)

-- Reopen console: both west camera and closed console re-homed onto Department AP.
walk_to(p3, 5, 2)
t.click(p3, 5, 3, assert(t.target_at(p3, 5, 3, "security_camera_console")))
t.run_ticks(2)
assert(
    eventually(function()
        return network_of(p3).parent_name == "Department AP"
            and #ui_controls.rows(console_data(p3).cameras or {}) == 2
    end, 6),
    "west camera and closed console re-home to newly rooted Department AP"
)
local dept_after = assert(hub_by_name(p3, "Department AP"), "Department AP listed after rooting")
assert(dept_after.rooted == true and dept_after.connected == true, "Department AP is rooted and connected")
t.run_seconds(2.5)
assert(
    network_of(p3).parent_name == "Department AP"
        and #ui_controls.rows(console_data(p3).cameras or {}) == 2,
    "re-homed devices remain stable on Department AP without oscillating"
)
assert(#t.ledger_rows("script_error") == 0, "no script errors in dynamic re-home bench")

-- ---------------------------------------------------------------
-- 4. Without power the panel opens and stays open.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "unpowered security camera bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [
                (2, 2, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "security_camera", { "mount": "north" }),
            ],
            items: [
                (2, 2, "screwdriver"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    0
)

local p4 = t.join("assistant")
t.run_seconds(2.5)
assert(assert(t.structure_at(2, 1)).state == "unpowered", "a camera without power is dark")
t.click(p4, 2, 2, assert(t.target_at(p4, 2, 2, "screwdriver")))
t.run_ticks(2)
t.click(p4, 2, 1, assert(t.target_at(p4, 2, 1, "security_camera")))
t.run_seconds(4.0)
assert(assert(t.structure_at(2, 1)).state == "panel_open", "the panel of a dark camera stays open")
assert(#t.ledger_rows("script_error") == 0, "no script errors in unpowered bench")

-- ---------------------------------------------------------------
-- 5. Direct bare-cable tap: powers from an own-tile cable and auto-joins
--    the APN on that cable with no outlet in cord reach and no AP anywhere.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "security camera direct cable tap bench",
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
                "#G.............o.#",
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
                (x: 15, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (13, 2, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "apn", { "device_link_1": "network_card", "mount": "north" }),
                (8, 1, "security_camera", { "mount": "north" }),
            ],
            machines: [
                (14, 3, "security_camera_console"),
            ],
            links: [
                (2, 1, 14, 3),
            ],
            labels: [
                (2, 1, "Cable APN"),
                (8, 1, "Cable Camera"),
            ],
        ),
    ],
    roof: [
        "..................",
        "..................",
        "..................",
        "..................",
        "..................",
    ],
)]==],
    0
)

local p5 = t.join("assistant")
t.run_seconds(3.0)
assert(assert(t.structure_at(8, 1)).state == "online", "camera on bare cable powers directly without a UOP in reach")

local tapped_hardwired = false
for _, row in t.ledger_rows("link_accepted") do
    if type(row.at) == "table" and row.hardwired == true then
        local at = row.at :: { [unknown]: unknown }
        if (at[1] or at.x) == 8 and (at[2] or at.y) == 1 then
            tapped_hardwired = true
        end
    end
end
assert(tapped_hardwired, "camera on bare cable hardwires directly to the APN on that cable")

t.click(p5, 14, 3, assert(t.target_at(p5, 14, 3, "security_camera_console")))
t.run_ticks(2)
assert(
    eventually(function()
        return #ui_controls.rows(console_data(p5).cameras or {}) == 1
    end, 6),
    "console on the APN discovers the cable-tapped camera without any access point"
)
local tapped_cameras = ui_controls.rows(console_data(p5).cameras or {})
assert(ui_controls.text(tapped_cameras[1].name) == "Cable Camera", "discovered camera is the cable-tapped camera")
local tapped_mac = ui_controls.text(tapped_cameras[1].mac)
local tapped_pane = ui_controls.number(ui_controls.rows(console_data(p5).panes or {})[1].pane_id)
local tapped_scope = assert(t.ui_document(p5, CONSOLE_CHANNEL), "tapped bench console document scope")
local tapped_select = "doc/" .. tapped_scope.document .. "/" .. tapped_scope.generation .. "/pane/" .. tostring(tapped_pane) .. "/select"
t.ui_edit(p5, tapped_select, tapped_mac)
t.ui_press(p5, tapped_select, "change")
t.run_ticks(3)
assert(assert(t.structure_at(8, 1)).state == "in_use", "cable-tapped camera enters in_use when watched on the console")
assert(#t.ledger_rows("script_error") == 0, "no script errors in direct cable tap bench")
