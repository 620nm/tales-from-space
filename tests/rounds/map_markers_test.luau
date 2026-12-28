-- Marker selection is observed through the body a player receives. The
-- markers themselves are deliberately invisible to that player.
local FILTERED = [==[(
    name: "marker filters",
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
                (1, 1, "player_spawn", { "jobs": "medic", "roles": "builder" }),
                (2, 1, "player_spawn", { "jobs": "medic", "roles": "crew" }),
                (3, 1, "player_spawn", { "jobs": "engineer", "fallback": true, "weight": 1000000 }),
                (4, 1, "player_spawn", { "fallback": true }),
                (5, 1, "threat_spawn", { "weight": 0 }),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
    ],
)]==]

-- Space Station's default role is crew. The medic therefore lands at the
-- crew point, not at the same-job point reserved for another role.
t.world(FILTERED, 0, "space_station")
assert(#t.ledger_rows("mob_spawned") == 0, "threat markers do not spawn mobs during map boot")
local medic = t.join("medic")
local x, y = t.pos(medic)
assert(x == 2 and y == 1, "the medic uses the matching job and role marker")

-- Both fallbacks are empty. The heavier one is reserved for engineers.
local assistant = t.join("assistant")
x, y = t.pos(assistant)
assert(x == 4 and y == 1, "the assistant cannot borrow the engineer's fallback")

local engineer = t.join("engineer")
x, y = t.pos(engineer)
assert(x == 3 and y == 1, "the engineer uses its job marker")

-- Free Build supplies its own default role. This exercises the same
-- marker schema with a different mode policy.
local FREE_BUILD = [==[(
    name: "builder markers",
    legend: { '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [
                (1, 1, "player_spawn", { "roles": "builder" }),
                (2, 1, "player_spawn", { "roles": "crew" }),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

t.world(FREE_BUILD, 0, "free_build")
local builder = t.join()
x, y = t.pos(builder)
assert(x == 1 and y == 1, "Free Build uses its builder role marker")

-- The only other marker is crew-only. The builder keeps the same dead body
-- until a jobless builder can actually use the repaired point.
t.move(builder, "east")
t.run_ticks(8)
local original = t.body_id(builder)
assert(t.set_composition(1, 1, "wall"))
t.set_health(builder, { oxy = 500 })
t.respawn(builder)
assert(t.body_id(builder) == original, "a blocked builder marker withholds the respawn")
assert(t.set_composition(1, 1, "floor"))
t.respawn(builder)
x, y = t.pos(builder)
assert(t.body_id(builder) ~= original and x == 1 and y == 1, "the repaired marker admits the retry")

-- Zero disables a point. A positive point remains usable beside it.
local DISABLED = [==[(
    name: "disabled marker",
    legend: { '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [
                (1, 1, "player_spawn", { "weight": 0 }),
                (2, 1, "player_spawn", { "weight": 1 }),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

t.world(DISABLED, 0, "space_station")
local available = t.join("engineer")
x, y = t.pos(available)
assert(x == 2 and y == 1, "a zero-weight marker is never selected")

-- A full page of disabled points and unmarked boxes comes before the
-- only human spawn and the only marked host, in both birth and tile order.
local placements: { string } = {}
for column = 1, 16 do
    for row = 1, 16 do
        placements[#placements + 1] = string.format(
            '(%d, %d, "player_spawn", { "weight": 0 }), (%d, %d, "access_point"),',
            column, row, column, row
        )
    end
end
local second_page = string.format(
    [==[(
        name: "marker pages",
        legend: {
            '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
            '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        },
        levels: [(
            rows: ["###################", %s "###################"],
            structures: [
                %s
                (17, 1, "player_spawn", { "jobs": "engineer" }),
                (17, 2, "player_spawn", { "jobs": "ai" }),
                (17, 2, "access_point"),
            ],
        )],
        roof: [%s],
    )]==],
    string.rep('"#.................#",', 16),
    table.concat(placements),
    string.rep('"...................",', 18)
)
t.world(second_page, 0, "space_station")
x, y = t.pos(t.join("engineer"))
assert(x == 17 and y == 1, "the cohort finds its marker beyond the first page")
x, y = t.pos(t.join("ai"))
assert(x == 17 and y == 2, "the late AI finds the marked host beyond the first page")

-- A 99:1 pair should visibly favor its high-weight point over a bounded
-- sample of late joins. The fixed seed makes this regression reproducible.
local WEIGHTED = [==[(
    name: "weighted markers",
    legend: { '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])) },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [
                (1, 1, "player_spawn", { "weight": 99 }),
                (2, 1, "player_spawn", { "weight": 1 }),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

t.world(WEIGHTED, 37, "space_station")
local favored = 0
local sample = 32
for _ = 1, sample do
    local player = t.join("engineer")
    x, y = t.pos(player)
    if x == 1 and y == 1 then
        favored += 1
    end
end
assert(
    favored >= 24,
    "relative weights favor the 99-point marker (" .. favored .. "/" .. sample .. ")"
)
