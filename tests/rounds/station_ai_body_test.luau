-- The station AI seats on a powered network hub. One hub is implicit; an
-- explicit AI spawn selects the intended hub when a map offers several.

local UNIQUE_ACCESS_POINT = [==[ (
    name: "station AI access point host",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: ["######", "#G...#", "######"],
            structures: [
                (3, 1, "player_spawn"),
                (2, 1, "apc"),
                (4, 1, "access_point", { "device_link_1": "network_card" }),
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: ["......", "......", "......"],
)]==]

t.world(UNIQUE_ACCESS_POINT, 0, "space_station")
local ai = t.join("ai")
local x, y = t.pos(ai)
assert(x == 4 and y == 1, "the sole powered access point hosts the station AI")
t.move(ai, "west")
x, y = t.pos(ai)
assert(x == 4 and y == 1, "the station AI core vetoes movement")

local EXPLICIT_ACCESS_POINT = [==[ (
    name: "marked station AI access point",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: ["#######", "#G....#", "#######"],
            structures: [
                (5, 1, "player_spawn"),
                (4, 1, "player_spawn", { "jobs": "ai" }),
                (2, 1, "apc"),
                (3, 1, "access_point", { "device_link_1": "network_card" }),
                (4, 1, "access_point", { "device_link_1": "network_card" }),
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [".......", ".......", "......."],
)]==]

t.world(EXPLICIT_ACCESS_POINT, 0, "space_station")
t.join("assistant")
local marked_ai = t.join("ai")
x, y = t.pos(marked_ai)
assert(x == 4 and y == 1, "an explicit AI job marker chooses one of multiple powered access points")

local APN_HOST = [==[ (
    name: "station AI APN host",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: ["######", "#G...#", "######"],
            structures: [
                (4, 1, "player_spawn"),
                (2, 1, "apn", { "device_link_1": "network_card" }),
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: ["......", "......", "......"],
)]==]

t.world(APN_HOST, 0, "space_station")
local apn_ai = t.join("ai")
x, y = t.pos(apn_ai)
assert(x == 2 and y == 1, "the sole powered APN hosts the station AI")

local OFFLINE = [==[ (
    name: "offline station AI",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [
                (1, 1, "player_spawn", { "jobs": "ai" }),
                (2, 1, "apc_no_cell"),
                (3, 1, "player_spawn"),
            ],
        ),
    ],
    roof: [".....", ".....", "....."],
)]==]

t.world(OFFLINE, 0, "space_station")
local offline_ai = t.join("ai")
x, y = t.pos(offline_ai)
assert(x == 1 and y == 1, "a mains-only APC cannot host the AI, so the normal job marker applies")
