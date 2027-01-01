-- Only a dedicated AI spawn on an unambiguous fitted box can seat the core.
local ROOM = [==[(
    name: "station AI host",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: ["#######", "#G....#", "#######"],
            structures: [
                (5, 1, "player_spawn", { "fallback": true }),
                %s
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

local function room(structures: string): ()
    t.world(string.format(ROOM, structures), 0, "space_station")
end

room([==[
    (2, 1, "apc"),
    (3, 1, "access_point", { "device_link_1": "network_card" }),
    (4, 1, "access_point", { "device_link_1": "network_card" }),
    (4, 1, "player_spawn", { "jobs": "ai" }),
]==])
t.join("assistant")
local ai = t.join("ai")
local x, y = t.pos(ai)
assert(x == 4 and y == 1, "a late AI joins at the marked access point among several")
t.move(ai, "west")
t.run_ticks(5)
x, y = t.pos(ai)
assert(x == 4 and y == 1, "the station AI core vetoes movement")

room([==[
    (2, 1, "apn", { "device_link_1": "network_card" }),
    (2, 1, "player_spawn", { "jobs": "ai" }),
    (3, 1, "player_spawn", { "jobs": "ai" }),
]==])
local apn_ai = t.join("ai")
x, y = t.pos(apn_ai)
assert(x == 2 and y == 1, "a second marked site with no box leaves the APN as the sole host")

-- An interrupted scan can also deliver zero rows. Only a completed scan
-- lets the allocator rule a second site out.
local hosts = t.content_module("station_ai/hosts")
local site_candidates = hosts.site_candidates :: (ThingPage) -> { unknown }?
local empty = site_candidates({ rows = {}, cut_short = false })
assert(empty and #empty == 0, "the marked tile is known to be empty")
assert(site_candidates({ rows = {}, cut_short = true }) == nil, "an interrupted site is unresolved")

-- A saved draft can still rank AI first on a map without a valid core.
local function expect_crew(structures: string, reason: string): ()
    room(structures)
    local candidate = t.connect()
    assert(t.prepare(candidate, {
        name = "Core Candidate",
        choices = { ranked = { "ai", "assistant" }, fallback = false },
    }))
    assert(t.ready(candidate))
    t.operator("start_now")
    t.run_ticks(1)
    local joined = t.ledger_rows("lunatic/tfs:joined_job")
    assert(#joined == 1 and (joined[1].fields :: { [string]: unknown }).job == "assistant", reason)
    assert(assert(t.body(candidate)).plan == "human", reason)
    assert(#t.script_errors() == 0, "a missing core is a normal admission decision")
end

expect_crew([==[
    (2, 1, "apc"),
    (4, 1, "access_point", { "device_link_1": "network_card" }),
    (4, 1, "player_spawn"),
]==], "a lone fitted access point with a general spawn cannot host AI")

expect_crew([==[
    (2, 1, "apc_no_cell"),
    (2, 1, "player_spawn", { "jobs": "ai" }),
]==], "a marked mains-only APC lacks a network card and the crew fallback cannot host AI")

expect_crew([==[
    (2, 1, "apc"),
    (3, 1, "player_spawn", { "jobs": "ai" }),
    (4, 1, "access_point", { "device_link_1": "network_card" }),
]==], "an AI marker beside the sole fitted access point cannot seat a core")

expect_crew([==[
    (2, 1, "apc"),
    (4, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
    (4, 1, "access_point", { "device_link_1": "network_card", "mount": "south" }),
    (4, 1, "player_spawn", { "jobs": "ai" }),
]==], "two fitted boxes on the marked tile make the core ambiguous")

expect_crew([==[
    (2, 1, "apn", { "device_link_1": "network_card" }),
    (2, 1, "player_spawn", { "jobs": "ai" }),
    (4, 1, "access_point", { "device_link_1": "network_card" }),
    (4, 1, "player_spawn", { "jobs": "ai" }),
]==], "a second marked site with its own fitted box rules out the first host")
