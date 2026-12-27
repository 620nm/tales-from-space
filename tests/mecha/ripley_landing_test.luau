-- A pilot put out of a Ripley never lands beyond a wall: with the one free tile
-- beside it taken, they come out past the person standing there, not in the
-- closed room two tiles the other way. A pane on an edge stops them too.
t.world(
    [==[(
    name: "ripley landing",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#...#..#",
                "########",
            ],
            structures: [
                (2, 1, "player_spawn", { "jobs": "assistant" }),
                (1, 1, "player_spawn", { "jobs": "engineer" }),
            ],
            mobs: [(3, 1, "ripley_mki")],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
    ],
)]==],
    0
)

local pilot = t.join("assistant")
local bystander = t.join("engineer")
t.run_seconds(0.5)

t.click(pilot, 3, 1, assert(t.target_at(pilot, 3, 1, 'name:APLU MK-I "Ripley"'), "ripley in reach"))
t.run_seconds(1.2)
assert(t.remote(pilot) ~= nil, "pilot boarded")
t.move(bystander, "east")
t.run_seconds(0.4)
local bystander_x = t.pos(bystander)
assert(bystander_x == 2, "bystander fills the only tile beside the ripley")

local cockpit = assert(t.ui_document(pilot, "cockpit"), "cockpit open")
t.ui_press(pilot, "doc/" .. cockpit.document .. "/" .. cockpit.generation .. "/eject")
t.run_ticks(3)
assert(t.remote(pilot) == nil, "eject ends control")
local pilot_x, pilot_y = t.pos(pilot)
assert(pilot_x == 1 and pilot_y == 1, "pilot lands on their own side of the wall")
assert(#t.script_errors() == 0, "no script errors in ripley_landing_test")

-- A pane on the edge between two tiles stops that way out as a wall does.
t.world(
    [==[(
    name: "ripley beside a pane",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "######",
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "assistant" }),
                (3, 1, "window", { "dir": "west" }),
            ],
            mobs: [(2, 1, "ripley_mki")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==],
    0
)

local boarder = t.join("assistant")
t.run_seconds(0.5)
t.click(boarder, 2, 1, assert(t.target_at(boarder, 2, 1, 'name:APLU MK-I "Ripley"'), "ripley in reach"))
t.run_seconds(1.2)
assert(t.remote(boarder) ~= nil, "boarder in the cockpit")
local panel = assert(t.ui_document(boarder, "cockpit"), "cockpit open")
t.ui_press(boarder, "doc/" .. panel.document .. "/" .. panel.generation .. "/eject")
t.run_ticks(3)
assert(t.remote(boarder) == nil, "eject ends control")
local boarder_x = t.pos(boarder)
assert(boarder_x == 1, "boarder lands on their own side of the pane")
assert(#t.script_errors() == 0, "no script errors beside the pane")
