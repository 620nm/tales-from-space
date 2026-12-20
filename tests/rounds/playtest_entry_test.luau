-- Playtest entry: the pack attaches each joiner to a Mind, then its
-- playtest assignment answers who enters — no draft, Ready, countdown,
-- or job board. Observed through the body and rows a player could cause.
local ROOM = [==[(
    name: "playtest entry room",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [(1, 1, "player_spawn")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

-- Free Build is the local playtest drop-in: the pack attaches a Mind,
-- then the mode's assignment seats the mapper — jobless, under a generated
-- name, at the spawn point. Without that assignment the Mind stays bodiless:
-- a playtest round runs no connection spawn of its own.
t.world(ROOM, 7, "free_build", { playtest = true })
assert(t.round_status().phase == "playing", "the Free Build playtest plays at once")
local builder = t.connect()
t.run_ticks(10)
local builder_body = assert(t.body(builder), "the assignment seats the mapper at connect")
assert(builder_body.animate, "and the body stands")
local bx, by = t.pos(builder)
assert(bx == 1 and by == 1, "at the map's spawn point")
assert(#t.ledger_rows("lunatic/tfs:joined_job") == 0, "jobless: the kit is gear, not a job")
local builder_named = t.ledger_rows("mind_named")
assert(#builder_named == 1, "one mind is named by the assignment")
local builder_name = builder_named[1].name
assert(
    type(builder_name) == "string" and builder_name:match("^%a+ %a+$") ~= nil,
    "under a generated crew name: " .. tostring(builder_name)
)

-- Space Station: the round is already playing before anyone connects,
-- and the first connect is admitted as an assistant under a generated
-- crew name without any preparation step.
t.world(ROOM, 7, "space_station", { playtest = true })
assert(t.round_status().phase == "playing", "a playtest round skips preparation")
local crew = t.connect()
t.run_ticks(10)
local crew_body = assert(t.body(crew), "the playtest assignment seats the joiner at connect")
assert(crew_body.animate, "and the body stands")
local x, y = t.pos(crew)
assert(x == 1 and y == 1, "at the map's spawn point")
local joined = t.ledger_rows("lunatic/tfs:joined_job")
assert(
    #joined == 1 and (joined[1].fields :: { [string]: unknown }).job == "assistant",
    "admitted as assistant"
)
local named = t.ledger_rows("mind_named")
assert(#named == 1, "one mind is named by the assignment")
local assigned_name = named[1].name
assert(
    type(assigned_name) == "string" and assigned_name:match("^%a+ %a+$") ~= nil,
    "under a generated crew name: " .. tostring(assigned_name)
)

-- No assignment can invent a spawn point: a playtest map with no
-- player_spawn marker admits nobody, and the round still plays.
local MARKERLESS = [==[(
    name: "playtest markerless",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

t.world(MARKERLESS, 7, "space_station", { playtest = true })
assert(t.round_status().phase == "playing", "the markerless playtest still plays")
local unseated = t.connect()
t.run_ticks(10)
local seated = pcall(function()
    return t.body(unseated)
end)
assert(not seated, "no marker, no body: the joiner stays bodiless")
assert(#t.ledger_rows("lunatic/tfs:joined_job") == 0, "and no job admission is rowed")
local heard = table.concat(t.messages(unseated), " | ")
assert(
    heard:find("fits you", 1, true) ~= nil,
    "and the joiner is told why, in words: " .. heard
)

-- The same words when markers exist but none fits this ask and none
-- is authored fallback: silence here was the defect.
local MEDIC_ONLY = [==[(
    name: "playtest medic only",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [(1, 1, "player_spawn", { "jobs": "medic" })],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

t.world(MEDIC_ONLY, 7, "free_build", { playtest = true })
local unfit = t.connect()
t.run_ticks(10)
local fit_seated = pcall(function()
    return t.body(unfit)
end)
assert(not fit_seated, "no fitting marker and no fallback: bodiless")
local fit_heard = table.concat(t.messages(unfit), " | ")
assert(
    fit_heard:find("fits you", 1, true) ~= nil,
    "and the joiner is told why, in words: " .. fit_heard
)

-- The fallback tier: the only marker names another job and role but
-- is authored fallback, so a playtester still lands on it — and so
-- does an ordinary Free Build joiner, through the same tier.
local FOREIGN_MARKER = [==[(
    name: "playtest foreign marker",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [(2, 1, "player_spawn", { "jobs": "medic", "roles": "crew", "fallback": true })],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

t.world(FOREIGN_MARKER, 7, "free_build")
local ordinary = t.connect()
t.run_ticks(10)
assert(t.body(ordinary) ~= nil, "an ordinary round falls back too")
x, y = t.pos(ordinary)
assert(x == 2 and y == 1, "on the only marker the map has")

t.world(FOREIGN_MARKER, 7, "free_build", { playtest = true })
local fallback_builder = t.connect()
t.run_ticks(10)
assert(t.body(fallback_builder) ~= nil, "the playtest fallback seats the builder anyway")
x, y = t.pos(fallback_builder)
assert(x == 2 and y == 1, "on the only marker the map has")
assert(#t.ledger_rows("lunatic/tfs:joined_job") == 0, "jobless: the kit is gear, not a job")
