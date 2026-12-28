-- Whose network a machine is on when nobody has said: the nearest provider's,
-- whatever powers it. A port stands in for the box its cable leads to, and an
-- access point is a provider of its own (the engine's
-- docs/devices/hardwired.md). A camera takes only power from a port
-- (`auto_join = "tap"`): it hardwires only to a cable directly under its tile,
-- and otherwise joins an access point by radio.
local power_window = require("@helpers/power_window")
local ui_controls = require("@helpers/ui_controls")

type Run = { channel: string, from: number, to: number }

local function world(name: string, middle: string, machines: string, structures: string, runs: { Run }): number
    local conduits = {}
    for _, run in runs do
        for x = run.from, run.to do
            conduits[#conduits + 1] =
                `(x: {x}, y: 1, conduit: "power", channel: "{run.channel}", kind: "cable", facing: 15)`
        end
    end
    t.world(
        string.format(
            [==[(
    name: "%s",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "################",
                "%s",
                "#..............#",
                "#..............#",
                "################",
            ],
            machines: [%s],
            structures: [(13, 2, "player_spawn"), %s],
            conduits: [%s],
        ),
    ],
)]==],
            name,
            middle,
            machines,
            structures,
            table.concat(conduits, ", ")
        ),
        0
    )
    local p = t.join()
    t.run_seconds(8)
    return p
end

-- The tile of whatever the thing on `x`, `y` last joined.
local function joined(x: number, y: number): string?
    local tiles: { [string]: string } = {}
    local parent: string? = nil
    for _, row in t.ledger_rows("link_accepted") do
        local at = row.at :: any
        local tile = `{at[1] or at.x},{at[2] or at.y}`
        tiles[row.child :: string] = tile
        if tile == `{x},{y}` then
            parent = row.parent :: string
        end
    end
    -- A box at the top of its tree joined nothing, so it has no tile here.
    return if parent == nil then nil else tiles[parent] or "box"
end

-- 1. PORTS CARRY A NETWORK. A camera at one end of the hull is on the console
-- at the other, through an access point at each end and the wire between.
local function console_cameras(box: string, runs: { Run }): number
    local p = world(
        "ports and networks",
        "#G.o.........o.#",
        '(14, 2, "security_camera_console")',
        string.format(
            [==[(2, 1, "%s"),
            (3, 1, "access_point", { "mount": "north" }),
            (4, 3, "security_camera", { "mount": "south" }),
            (12, 1, "access_point", { "mount": "north" })]==],
            box
        ),
        runs
    )
    assert(assert(t.structure_at(4, 3)).state == "online", "the camera is on its access point")
    t.click(p, 14, 2, assert(t.target_at(p, 14, 2, "security_camera_console")))
    t.run_seconds(1)
    local panel = ui_controls.record(assert(t.ui(p, "security_cameras"), "the console opens"))
    return #ui_controls.rows(ui_controls.record(panel.data).cameras or {})
end

local ROOM: { Run } =
    { { channel = "l2", from = 1, to = 2 }, { channel = "l1", from = 2, to = 13 } }
assert(console_cameras("apn", ROOM) == 1, "two ports on one box are one network")
local wired = 0
for _, row in t.ledger_rows("link_accepted") do
    if row.hardwired == true then
        wired += 1
    end
end
assert(wired == 2, "the box holds both access points and not the camera: " .. wired)
assert(console_cameras("apc", ROOM) == 0, "a box with no network card hands on power alone")

-- The mains run on under the ports, and a port powers from them first. The
-- network is on the other line all the same.
assert(
    console_cameras("apn", { { channel = "l2", from = 1, to = 13 }, { channel = "l1", from = 2, to = 13 } })
        == 1,
    "a port hands on a network it takes no power from"
)
assert(assert(t.outlet_at(3, 1)).feed == "l2", "and its power is the mains'")

-- 2. THE NEAREST PROVIDER. One vent stands by the port and one by the access
-- point; neither has a cable of its own.
local viewer = world(
    "nearest provider",
    "#G.o...........#",
    "",
    [==[(2, 1, "apn"),
    (7, 1, "access_point", { "mount": "north" }),
    (4, 3, "vent"),
    (7, 3, "vent")]==],
    { { channel = "l2", from = 1, to = 2 }, { channel = "l1", from = 2, to = 3 } }
)
assert(joined(7, 1) == "box", "the access point is on the box's wire")
assert(joined(4, 3) == "box", "the vent by the port is on the box")
assert(joined(7, 3) == "7,1", "the vent by the access point is on that")

-- It moves only when what it has is gone.
assert(t.destroy(assert(t.structure_at(7, 1)).entity) == nil, "the access point comes down")
t.run_seconds(5)
assert(joined(7, 3) == "box", "the vent falls back to the port in reach")

-- 3. THE LAMPS. An open port says which cable layers carry a network, and
-- whether a working machine here is on it.
local function lamp(state: string): boolean
    return t.target_at(viewer, 3, 1, "sprite:uop_net_l1_" .. state) ~= nil
end
for _ = 1, 10 do
    t.move(viewer, "west")
    t.run_ticks(5)
end
assert(assert(t.outlet_at(3, 1)).links.l1 == "linked", "both vents are on the box through this port")
assert(not lamp("linked"), "a shut lid hides the lamp")
t.click(viewer, 3, 1, assert(t.target_at(viewer, 3, 1, "utility_outlet_port")))
t.run_ticks(2)
assert(lamp("linked"), "an open one shows it blue")
assert(assert(t.outlet_at(3, 1)).links.l2 == "none", "no cable, no network")

-- The breaker goes: the vents stop, and the box is still there to be joined.
t.click(viewer, 2, 1, assert(t.target_at(viewer, 2, 1, "apn")))
t.tick()
power_window.toggle(viewer, "gates_master")
t.run_seconds(4)
assert(lamp("available"), "nothing here is using it: white")
power_window.toggle(viewer, "gates_master")
t.run_seconds(4)
assert(lamp("linked"), "and blue again with the breaker in")

-- The box dies, and its network with it.
assert(t.destroy(assert(t.structure_at(1, 1)).entity) == nil, "the generator is gone")
t.set_store_charge(2, 1, 0)
t.run_seconds(5)
assert(assert(t.outlet_at(3, 1)).links.l1 == "none", "a dead box offers nothing")
assert(not lamp("available") and not lamp("linked"), "so the lamp is dead")
