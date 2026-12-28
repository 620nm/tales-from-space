-- A pilot put out of a Ripley never lands beyond a wall: with the near tile
-- occupied, they come out past the person standing there. A pane facing a
-- farther route stops them too. With no way out, an unload says so and the
-- hull's destruction still sets the pilot down.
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
                (2, 1, "window", { "dir": "north" }),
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

t.click(pilot, 3, 1, (assert(t.target_at(pilot, 3, 1, 'name:APLU MK-I "Ripley"'), "ripley in reach")))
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

-- When the near tile is occupied, a west-facing pane blocks the clear route
-- two tiles east. The pilot lands two tiles west, past the person in the way.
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
                "#######",
                "#.....#",
                "#######",
            ],
            structures: [
                (2, 1, "player_spawn", { "jobs": "assistant" }),
                (1, 1, "player_spawn", { "jobs": "engineer" }),
                (4, 1, "window", { "dir": "west" }),
            ],
            mobs: [(3, 1, "ripley_mki")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0
)

local boarder = t.join("assistant")
local bystander = t.join("engineer")
t.run_seconds(0.5)
t.click(boarder, 3, 1, (assert(t.target_at(boarder, 3, 1, 'name:APLU MK-I "Ripley"'), "ripley in reach")))
t.run_seconds(1.2)
assert(t.remote(boarder) ~= nil, "boarder in the cockpit")
t.move(bystander, "east")
t.run_seconds(0.4)
local bystander_x = t.pos(bystander)
assert(bystander_x == 2, "bystander fills the tile beside the ripley")
local panel = assert(t.ui_document(boarder, "cockpit"), "cockpit open")
t.ui_press(boarder, "doc/" .. panel.document .. "/" .. panel.generation .. "/eject")
t.run_ticks(3)
assert(t.remote(boarder) == nil, "eject ends control")
local boarder_x, boarder_y = t.pos(boarder)
assert(boarder_x == 1 and boarder_y == 1, "boarder lands past the occupied tile, before the pane")
assert(#t.script_errors() == 0, "no script errors beside the pane")

-- A Ripley shut in on all four sides, with a second one across a corner.
t.world(
    [==[(
    name: "ripley boxed in",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '|': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "reinforced_window_pane")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "##|####",
                "#|.|###",
                "#.|...#",
                "#######",
            ],
            structures: [
                (1, 3, "player_spawn", { "jobs": "assistant" }),
                (4, 3, "player_spawn", { "jobs": "engineer" }),
            ],
            mobs: [(2, 2, "ripley_mki"), (3, 3, "ripley_mki")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0
)

local captive = t.join("assistant")
local wrecker = t.join("engineer")
t.run_seconds(0.5)
t.click(captive, 2, 2, (assert(t.target_at(captive, 2, 2, 'name:APLU MK-I "Ripley"'), "boxed ripley in reach")))
t.run_seconds(1.2)
assert(t.remote(captive) ~= nil, "captive in the cockpit")

t.staff_edit({ Spawn = { kind = "structure", prototype = "crate", pos = { x = 1, y = 3, z = 0 } } })
t.run_ticks(2)
t.remote_click(captive, 1, 3, (assert(t.remote_target_at(captive, 1, 3, "crate"), "crate across the corner")))
t.run_seconds(1.7)
assert(t.remote_target_at(captive, 1, 3, "crate") == nil, "the crate is in the hold")
t.staff_edit({ Spawn = { kind = "structure", prototype = "locker", pos = { x = 1, y = 3, z = 0 } } })
t.run_ticks(2)
t.click(wrecker, 3, 3, (assert(t.target_at(wrecker, 3, 3, 'name:APLU MK-I "Ripley"'), "second ripley in reach")))
t.run_seconds(1.2)
assert(t.remote(wrecker) ~= nil, "engineer in the second cockpit")
for _ = 1, 20 do
    local hull = t.remote_target_at(wrecker, 2, 2, "APLU")
    if hull == nil or t.remote(captive) == nil then
        break
    end
    t.remote_click(wrecker, 2, 2, hull)
    t.run_seconds(1.6)
end
t.run_seconds(3)
assert(t.remote(captive) == nil, "destruction ends control")
assert(t.remote_target_at(wrecker, 2, 2, "APLU") == nil, "the hull is gone")
local captive_x, captive_y = t.pos(captive)
assert(
    captive_x == 2 and captive_y == 2,
    `the pilot is set down where the hull stood, got {captive_x}, {captive_y}`
)
-- Cargo may come down under the other mech, where a body cannot stand.
local lies: { string } = {}
for _, at in { { 1, 3 }, { 2, 2 }, { 3, 3 } } do
    local thing = t.structure_at(at[1], at[2])
    table.insert(lies, `{at[1]},{at[2]}={if thing ~= nil then thing.id else "nothing"}`)
end
local fallen = t.structure_at(3, 3)
assert(fallen ~= nil and fallen.id == "crate", "the cargo comes down in the open corner: " .. table.concat(lies, " "))
assert(t.remote_target_at(wrecker, 2, 2, "ripley wreckage") ~= nil, "and the wreckage lies there")
assert(#t.script_errors() == 0, "no script errors around the boxed ripley")

-- The same cell with its corner free: who climbed in across it climbs out.
t.world(
    [==[(
    name: "ripley open corner",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#####", "##.##", "#.###", "#####"],
            structures: [(1, 3, "player_spawn", { "jobs": "assistant" })],
            mobs: [(2, 2, "ripley_mki")],
        ),
    ],
    roof: [".....", ".....", ".....", ".....", "....."],
)]==],
    0
)
local visitor = t.join("assistant")
t.run_seconds(0.5)
t.click(visitor, 2, 2, (assert(t.target_at(visitor, 2, 2, 'name:APLU MK-I "Ripley"'), "ripley across the corner")))
t.run_seconds(1.2)
local visitor_panel = assert(t.ui_document(visitor, "cockpit"), "visitor's cockpit open")
t.ui_press(visitor, "doc/" .. visitor_panel.document .. "/" .. visitor_panel.generation .. "/eject")
t.run_seconds(2)
assert(t.remote(visitor) == nil, "visitor out of the cockpit")
local visitor_x, visitor_y = t.pos(visitor)
assert(visitor_x == 1 and visitor_y == 3, "visitor leaves by the open corner")

-- With a crate aboard and something on the one free corner, nothing gets out.
t.click(visitor, 2, 2, (assert(t.target_at(visitor, 2, 2, 'name:APLU MK-I "Ripley"'), "the same ripley again")))
t.run_seconds(1.2)
assert(t.remote(visitor) ~= nil, "visitor back in the cockpit")
t.staff_edit({ Spawn = { kind = "structure", prototype = "crate", pos = { x = 1, y = 3, z = 0 } } })
t.run_ticks(2)
t.remote_click(visitor, 1, 3, (assert(t.remote_target_at(visitor, 1, 3, "crate"), "crate across the corner")))
t.run_seconds(1.7)
assert(t.remote_target_at(visitor, 1, 3, "crate") == nil, "the crate is in the hold")
t.staff_edit({ Spawn = { kind = "structure", prototype = "locker", pos = { x = 1, y = 3, z = 0 } } })
t.run_ticks(2)
t.messages(visitor)
local hold = assert(t.ui_document(visitor, "cockpit"), "cockpit open")
t.ui_press(visitor, "doc/" .. hold.document .. "/" .. hold.generation .. "/cargo/1/unload")
t.run_seconds(3)
local heard = table.concat(t.messages(visitor), " | ")
assert(string.find(heard, "There is no clear space to unload.", 1, true) ~= nil, "the pilot is told, got: " .. heard)
assert(t.remote_target_at(visitor, 1, 3, "crate") == nil, "and the crate stays aboard")
assert(#t.script_errors() == 0, "no script errors at the open corner")
