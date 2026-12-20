-- Try it in a live round: a connected Space Station joiner, still bodiless
-- in preparation, posts a playtest map. The handoff seats them through the
-- mode's playtest entry on the POSTED map's own player spawn, never the
-- live map's; a map with no fallback spawn is refused when posted.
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

-- A map with no fallback player spawn never installs: the mode's map rule
-- refuses it at post time, before any handoff.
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
local refused = t.post_playtest(latecomer, MARKERLESS)
assert(not refused.accepted and refused.fault == "refused", `refused at post: {refused.fault}`)
local reason = assert(refused.reason, "the refusal carries the rule's words")
assert(reason:find("fallback", 1, true) ~= nil, reason)
assert(refused.instance == nil, "and nothing is installed")
assert(bodiless(latecomer), "the latecomer stays bodiless")
