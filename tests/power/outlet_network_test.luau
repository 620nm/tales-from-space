-- A port hands on the network of the box behind it. An access point corded
-- into one is under that box with nobody joining it, so a camera at one end
-- of the hull is on the console at the other through two ports and the wire
-- between them. The camera itself takes only power from the port
-- (`hardwire = false`): its network is the access point's, by radio.
--
-- The same room behind a power-only box has its lights and no network: each
-- access point stands alone, and the console finds nothing.
local ui_controls = require("@helpers/ui_controls")

local function console_cameras(box: string): number
    t.world(
        string.format(
            [==[(
    name: "ports and networks",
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
                "#G.o.........o.#",
                "#..............#",
                "################",
            ],
            machines: [(14, 2, "security_camera_console")],
            structures: [
                (13, 2, "player_spawn"),
                (2, 1, "%s"),
                (3, 1, "access_point", { "mount": "north" }),
                (4, 1, "security_camera", { "mount": "north" }),
                (12, 1, "access_point", { "mount": "north" }),
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                %s
            ],
        ),
    ],
)]==],
            box,
            (string.gsub(
                "2,3,4,5,6,7,8,9,10,11,12,13",
                "(%d+),?",
                '(x: %1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15), '
            ))
        ),
        0
    )
    local p = t.join()
    t.run_seconds(8)
    assert(assert(t.structure_at(4, 1)).state == "online", "the camera is on its access point")
    t.click(p, 14, 2, assert(t.target_at(p, 14, 2, "security_camera_console")))
    t.run_seconds(1)
    local panel = ui_controls.record(assert(t.ui(p, "security_cameras"), "the console opens"))
    return #ui_controls.rows(ui_controls.record(panel.data).cameras or {})
end

assert(console_cameras("apn") == 1, "two ports on one box are one network")
local sewn = 0
for _, row in t.ledger_rows("link_accepted") do
    if row.hardwired == true then
        sewn += 1
    end
end
assert(sewn == 2, "the box holds both access points and not the camera: " .. sewn)

assert(console_cameras("apc") == 0, "a box with no network card hands on power alone")
