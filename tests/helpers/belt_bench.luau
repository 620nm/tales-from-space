-- A room with one ten-tile conveyor belt: east along row 2 from x = 2, round
-- the corner at (9, 2) and south to (9, 4), so what rides it is set down at
-- (9, 5). The only outlet stands five tiles from its far end, well out of
-- reach of its near one.
local power = require("@helpers/power")

local belt_bench = {}

belt_bench.EARTH = 9.80665
belt_bench.END_X, belt_bench.END_Y = 9, 5
-- Ten tiles at 0.2 s, and slack for the last to land.
belt_bench.RIDE_SECONDS = 2.6
-- How long a charged box takes to look at its cell and open its gates again.
belt_bench.BOX_SETTLES = 6.0

local GENERATOR = { 13, 5 }
local BOX = { 14, 5 }

local BELTS = [==[
                (2, 2, "conveyor_belt", { "dir": "east" }),
                (3, 2, "conveyor_belt", { "dir": "east" }),
                (4, 2, "conveyor_belt", { "dir": "east" }),
                (5, 2, "conveyor_belt", { "dir": "east" }),
                (6, 2, "conveyor_belt", { "dir": "east" }),
                (7, 2, "conveyor_belt", { "dir": "east" }),
                (8, 2, "conveyor_belt", { "dir": "east" }),
                (9, 2, "conveyor_belt", { "dir": "south" }),
                (9, 3, "conveyor_belt", { "dir": "south" }),
                (9, 4, "conveyor_belt", { "dir": "south" }),
]==]

export type Extras = {
    structures: string?,
    items: string?,
    links: string?,
    files: string?,
    conduits: string?,
    gravity: number?,
}

-- Builds the room with map rows added; the player starts at (1, 4).
function belt_bench.world(extras: Extras): number
    local gravity = extras.gravity or belt_bench.EARTH
    local environment = if gravity > 0
        then `(gravity_m_s2: Exact({gravity}))`
        else "(kind: Exact(space), gravity_m_s2: Exact(0.0))"
    t.world(
        [==[(
    name: "belt bench",
    environment: ]==] .. environment .. [==[,
    files: {]==] .. (extras.files or "") .. [==[},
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
                "#..............#",
                "#..............#",
                "#..............#",
                "#.............o#",
                "#............G.#",
                "################",
            ],
            structures: [
                (1, 4, "player_spawn"),
                (14, 5, "apn"),
]==] .. BELTS .. (extras.structures or "") .. [==[
            ],
            items: []==] .. (extras.items or "") .. [==[],
            links: []==] .. (extras.links or "") .. [==[],
            conduits: [
                (x: 13, y: 5, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 14, y: 5, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 14, y: 5, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 14, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
]==] .. (extras.conduits or "") .. [==[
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
        "................",
    ],
)]==],
        0
    )
    local player = t.join()
    t.run_ticks(3)
    return player
end

function belt_bench.cut_power(): ()
    power.cut({ GENERATOR }, { BOX })
end

function belt_bench.restore_power(): ()
    t.staff_edit({
        Spawn = { kind = "structure", prototype = "generator", pos = { x = GENERATOR[1], y = GENERATOR[2], z = 0 } },
    })
    -- The box gives equipment nothing while its own cell is low.
    t.set_store_charge(BOX[1], BOX[2], 1.0)
    power.pass()
    t.run_seconds(belt_bench.BOX_SETTLES)
end

-- Stands the player on a tile without walking them there.
function belt_bench.put(player: number, x: number, y: number): ()
    t.staff_edit({ Move = { target = t.body_id(player), pos = { x = x, y = y, z = 0 } } })
    t.run_ticks(1)
end

function belt_bench.at(player: number, x: number, y: number, why: string): ()
    local at_x, at_y = t.pos(player)
    assert(at_x == x and at_y == y, `{why}: at {at_x},{at_y}`)
end

-- Puts the player on a belt tile and says where the belt has left them once it
-- has had time to run its length.
function belt_bench.ride(player: number, x: number, y: number): (number, number)
    belt_bench.put(player, x, y)
    t.run_seconds(belt_bench.RIDE_SECONDS)
    return t.pos(player)
end

function belt_bench.click(player: number, x: number, y: number, name: string, gesture: string?): ()
    local target = assert(t.target_at(player, x, y, name), `{name} is in view at {x},{y}`)
    if gesture ~= nil then
        t.use_item(player, target, gesture)
    else
        t.click(player, x, y, target)
    end
    t.run_ticks(2)
end

return belt_bench
