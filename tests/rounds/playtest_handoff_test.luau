-- Try it in a live round: a connected Space Station joiner, still bodiless
-- in preparation, posts a playtest map. The handoff seats them through the
-- mode's playtest entry on the posted map, even during fallback placement.
local ROOM = [==[(
    name: "playtest handoff live room",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [(3, 1, "player_spawn", { "fallback": true })],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

local function bodiless(player: number): boolean
    local seated = pcall(function()
        return t.body(player)
    end)
    return not seated
end

t.world(ROOM, 7, "space_station")
assert(t.round_status().phase == "preparing", "the live round is still preparing")
local poster = t.connect()
t.run_ticks(10)
assert(bodiless(poster), "a joiner waits bodiless through preparation")

-- `closet_cut_test.ron`'s one player spawn, a fallback, is at (1, 0); a
-- body handed over by transfer would land on the first open tile, (0, 0).
local post = t.post_playtest(poster, { file = "closet_cut_test.ron" })
assert(post.accepted, `the post is accepted: {post.reason}`)
local plane = assert(post.plane, "the posted map lives")
local origin = assert(post.origin, "at an origin")
local body = assert(t.body(poster), "the handoff seats the poster")
assert(body.animate, "and the body stands")
local stands = t.inspect(t.body_id(poster), "EntityPlane") :: { plane: number }
assert(stands.plane == plane, `on the posted map's plane {plane}, not the live one: {stands.plane}`)
local x, y = t.pos(poster)
assert(
    x == origin.x + 1 and y == origin.y,
    `at the posted map's player spawn, got ({x}, {y})`
)
local joined = t.ledger_rows("lunatic/tfs:joined_job")
assert(
    #joined == 1 and (joined[1].fields :: { [string]: unknown }).job == "assistant",
    "admitted by the mode's playtest entry, as an assistant"
)

-- Only the configured fallback can enter this room without a marker.
local MARKERLESS = [==[(
    name: "playtest handoff markerless",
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

local latecomer = t.connect()
t.run_ticks(10)
local refused = t.post_playtest(latecomer, MARKERLESS, "medic")
assert(not refused.accepted and refused.fault == "refused", `refused at post: {refused.fault}`)
assert(refused.reason, "the refusal carries the rule's words")
assert(refused.instance == nil, "and nothing is installed")
assert(bodiless(latecomer), "the latecomer stays bodiless")

local safe = t.post_playtest(latecomer, MARKERLESS)
assert(safe.accepted, `the default job can find its own ground: {safe.reason}`)
local room = assert(safe.origin)
x, y = t.pos(latecomer)
assert(x >= room.x + 1 and x <= room.x + 3 and y == room.y + 1, "inside the posted room")
assert(t.worn(latecomer).id == "id_assistant", "the fallback supplies the kit")

-- A rejected post releases its map. A retry can keep searching beyond a
-- large unbreathable room without ever using a tile from an earlier post.
local wall = string.format("%q", string.rep("#", 24))
local rows = { wall }
local painted: { string } = {}
for row = 1, 14 do
    rows[#rows + 1] = string.format("%q", "#" .. string.rep(".", 22) .. "#")
    for column = 1, 22 do
        painted[#painted + 1] = string.format('(%d, %d, "nitrogen")', column, row)
    end
end
rows[#rows + 1] = wall
rows[#rows + 1] = string.format("%q", "#.." .. string.rep("#", 21))
rows[#rows + 1] = wall
local roof = table.create(#rows, string.format("%q", string.rep(".", 24)))
local nitrogen = string.format([==[(
    name: "unbreathable hall",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(rows: [%s], painted: [%s])],
    roof: [%s],
    blends: { "nitrogen": (rows: [("n2", 41.6)], temperature_k: 293.15, amount: per_m3) },
)]==], table.concat(rows, ","), table.concat(painted, ","), table.concat(roof, ","))
local landed = false
for _ = 1, 8 do
    local attempt = t.post_playtest(latecomer, nitrogen, "assistant")
    if attempt.accepted then
        local base = assert(attempt.origin)
        x, y = t.pos(latecomer)
        assert(y == base.y + 16 and (x == base.x + 1 or x == base.x + 2), "only the far room has air")
        landed = true
        break
    end
    assert(attempt.fault == "handoff_refused" and not attempt.instance, `only a refused seat can retry: {attempt.reason}`)
end
assert(landed, "the poster reaches the breathable room across private retries")
