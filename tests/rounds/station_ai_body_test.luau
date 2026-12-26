-- The AI's playable body stays fixed on its network uplink. Job admission uses
-- the sole root directly, or an explicit AI marker when roots are ambiguous.
local UNIQUE_UPLINK = [==[(
    name: "station AI root",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [(1, 1, "player_spawn"), (3, 1, "station_ai_uplink")],
        ),
    ],
    roof: [".....", ".....", "....."],
)]==]

t.world(UNIQUE_UPLINK, 0, "space_station")
local ai = t.join("ai")
local x, y = t.pos(ai)
assert(x == 3 and y == 1, "the sole network uplink hosts the station AI")
t.move(ai, "west")
x, y = t.pos(ai)
assert(x == 3 and y == 1, "the station AI core vetoes movement")

local EXPLICIT_UPLINK = [==[(
    name: "marked station AI root",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["######", "#....#", "######"],
            structures: [
                (1, 1, "station_ai_uplink"),
                (4, 1, "station_ai_uplink"),
                (2, 1, "player_spawn"),
                (4, 1, "player_spawn", { "jobs": "ai" }),
            ],
        ),
    ],
    roof: ["......", "......", "......"],
)]==]

t.world(EXPLICIT_UPLINK, 0, "space_station")
t.join("assistant")
local marked_ai = t.join("ai")
x, y = t.pos(marked_ai)
assert(x == 4 and y == 1, "an explicit AI job marker chooses one of multiple uplinks")

local OFFLINE = [==[(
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
                (3, 1, "player_spawn"),
            ],
        ),
    ],
    roof: [".....", ".....", "....."],
)]==]

t.world(OFFLINE, 0, "space_station")
local offline_ai = t.join("ai")
x, y = t.pos(offline_ai)
assert(x == 1 and y == 1, "without an uplink, normal job marker selection still applies")
