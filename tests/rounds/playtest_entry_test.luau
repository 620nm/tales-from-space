-- Playtest entry: the pack attaches each joiner to a Mind, then its
-- playtest assignment answers who enters — no draft, Ready, countdown,
-- or job board. Observed through the body and rows a player could cause.
local ui_controls = require("@helpers/ui_controls")

local ROOM = [==[(
    name: "playtest entry room",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [(1, 1, "player_spawn", { "fallback": true })],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

local function bodiless(player: number): boolean
    local ok, body = pcall(t.body, player)
    return not ok or body == nil
end

-- Free Build without a selected job seats a builder under a generated
-- name. A playtest round runs no connection spawn of its own.
t.world(ROOM, 7, "free_build", { playtest = true })
assert(t.round_status().phase == "playing", "the Free Build playtest plays at once")
local builder = t.connect()
t.run_ticks(10)
local builder_body = assert(t.body(builder), "the assignment seats the mapper at connect")
assert(builder_body.animate, "and the body stands")
assert(t.worn(builder).id == "id_engineering", "an unassigned builder keeps the mode's kit")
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

-- The station's fallback job can start on safe floor without a marker.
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
local assistant = t.connect()
t.run_ticks(10)
assert(assert(t.body(assistant)).animate and t.worn(assistant).id == "id_assistant", "the assistant stands in kit")
x, y = t.pos(assistant)
assert(y == 1 and x >= 1 and x <= 3, "the assistant starts on the enclosed floor")
joined = t.ledger_rows("lunatic/tfs:joined_job")
assert(#joined == 1 and ui_controls.record(joined[1].fields).job == "assistant", "the fallback takes a job")

-- With no safe floor left, even the fallback job must wait.
t.world(MARKERLESS, 7, "space_station", { playtest = true })
for column = 1, 3 do
    assert(t.set_composition(column, 1, "wall"), "block every floor tile before the join")
end
local unseated = t.connect()
t.run_ticks(10)
assert(bodiless(unseated), "the fallback cannot put a body inside a wall")
assert(#t.ledger_rows("lunatic/tfs:joined_job") == 0, "and no job admission is rowed")
local heard = table.concat(t.messages(unseated), " | ")
assert(
    heard:find("fits you", 1, true) ~= nil,
    "and the joiner is told why, in words: " .. heard
)

-- Past 4,096 cells of space, seven sealed pockets and two contaminated
-- tiles exceed a page. Loose tools occupy one of the two walkable tiles
-- in the last room without blocking the other one's exit.
local void = string.rep(" ", 64)
local rows = table.create(67, string.format("%q", void))
local roof = table.create(67, string.format("%q", string.rep(".", 64)))
rows[65] = string.format("%q", string.rep("#", 22) .. string.rep(" ", 42))
rows[66] = string.format("%q", "#.#..##.#.#.#.#.#.#..#" .. string.rep(" ", 42))
rows[67] = rows[65]
local sparse = string.format([==[(
    name: "outer rooms",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(rows: [%s], items: [(19, 65, "crowbar"), (19, 65, "wrench")])],
    roof: [%s],
)]==], table.concat(rows, ","), table.concat(roof, ","))
t.world(sparse, 7, "space_station", { playtest = true })
assert(t.foul_room(3, 65, "co2", 500) and t.foul_room(4, 65, "co2", 500))
local visitor = t.connect()
t.run_ticks(1)
x, y = t.pos(visitor)
assert(t.item_at(19, 65, "crowbar") ~= nil, "the loose tools still occupy the first clear tile")
assert(x == 20 and y == 65, "the fallback reaches the vacant floor past space, hazards and loose tools")

-- A jobless Free Build join still needs a matching marker.
local MEDIC_ONLY = [==[(
    name: "playtest medic only",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [(2, 1, "player_spawn", { "jobs": "medic", "roles": "builder" })],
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
assert(bodiless(unfit), "no fitting marker and no fallback: bodiless")
local fit_heard = table.concat(t.messages(unfit), " | ")
assert(
    fit_heard:find("fits you", 1, true) ~= nil,
    "and the joiner is told why, in words: " .. fit_heard
)

-- Fallback markers still honor job and mode filters.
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
assert(bodiless(ordinary), "a crew medic's fallback cannot seat a Free Build joiner")

t.world(FOREIGN_MARKER, 7, "free_build", { playtest = true })
local fallback_builder = t.connect()
t.run_ticks(10)
assert(bodiless(fallback_builder), "the same filters apply to an unassigned playtester")
assert(#t.ledger_rows("lunatic/tfs:joined_job") == 0, "a refused builder takes no job")

-- The editor posts a role for just its own session. A matching marker is
-- enough to take that job, even on a map with no general fallback.
t.world_file("relay_workshop.ron", 7, "free_build", { playtest = true })
local mapper = t.connect()
local neighbor = t.connect()
t.run_ticks(10)
local neighbor_body = t.body_id(neighbor)
local medical = t.post_playtest(mapper, MEDIC_ONLY, "medic")
assert(medical.accepted, `the medic can use the medic-only map: {medical.reason}`)
local clinic = assert(medical.origin, "the posted clinic has an origin")
x, y = t.pos(mapper)
assert(x == clinic.x + 2 and y == clinic.y + 1, "the new body stands at the selected job's marker")
assert(t.worn(mapper).id == "id_medical", "the selected job supplies the kit")
local admissions = t.ledger_rows("lunatic/tfs:joined_job")
assert(#admissions == 1 and ui_controls.record(admissions[1].fields).job == "medic", "medic admitted")
assert(t.ui(mapper, "crew") == nil, "a selected job does not open a crew board in Free Build")

local medic_body = t.body_id(mapper)
local function refuses(map: string, job: string): ()
    local refusal = t.post_playtest(mapper, map, job)
    assert(not refusal.accepted and refusal.instance == nil, `no install for ineligible {job}`)
    assert(t.body_id(mapper) == medic_body, "a refused selection keeps the current body")
end
refuses(MEDIC_ONLY, "engineer")
refuses(FOREIGN_MARKER, "medic")
refuses(ROOM, "unknown")
refuses(ROOM, "ai")

-- Give the new clinic its own name so the mapper's save identifies it.
local repost = string.gsub(MEDIC_ONLY, "playtest medic only", "second clinic")
local posted = t.post_playtest(mapper, repost, "assistant")
assert(posted.accepted, `the assistant can enter the clinic: {posted.reason}`)
local origin = assert(posted.origin, "the reposted clinic has an origin")
assert(t.saved_map(mapper):find("second clinic", 1, true), "the assistant stands in the newly posted clinic")
x, y = t.pos(mapper)
assert(y == origin.y + 1 and (x == origin.x + 1 or x == origin.x + 3), "only unmarked floor is eligible")
assert(t.worn(mapper).id == "id_assistant", "the new body has the assistant kit")
admissions = t.ledger_rows("lunatic/tfs:joined_job")
assert(#admissions == 2 and ui_controls.record(admissions[2].fields).job == "assistant", "assistant admitted")

-- An AI needs the fixed core, its radio, and a working private console.
local workshop_map = { file = "relay_workshop.ron" }
local workshop = t.post_playtest(mapper, workshop_map, "ai")
assert(workshop.accepted, `the workshop has a fitted AI host: {workshop.reason}`)
local deck = assert(workshop.origin, "the posted workshop has an origin")
x, y = t.pos(mapper)
assert(x == deck.x + 3 and y == deck.y + 1, "the AI starts on the marked access point")
assert(assert(t.body(mapper)).plan == "station_ai", "the AI controls its core")
assert(t.worn(mapper).back == "radio_pack", "the core wears its radio")
t.run_seconds(3)
local duplicate = t.post_playtest(neighbor, workshop_map, "ai")
assert(
    not duplicate.accepted and duplicate.fault == "handoff_refused",
    `a second playtester cannot take over the occupied console: {duplicate.reason}`
)
t.ui_press(mapper, "ai/tab/cameras")
t.run_ticks(2)
local panel = ui_controls.record(t.ui(mapper, "station_ai"))
local network = ui_controls.record(panel.data)
assert(network.online == true and network.tab == "cameras", "the AI can use the workshop console")
assert(t.body_id(neighbor) == neighbor_body, "the other connection keeps its body")
assert(t.ui(neighbor, "station_ai") == nil, "the other connection has no AI console")

-- The live map has the same workshop on its own plane. Only the posted
-- map's Cyborg should appear on this console.
local shells = ui_controls.rows(network.shells)
assert(#shells == 1, "the posted workshop commissions only its own Cyborg")
t.ui_press(mapper, "ai/deploy/" .. ui_controls.text(shells[1].id))
t.run_ticks(2)
assert(t.remote(mapper) ~= nil, "the playtester can pilot the posted shell")
t.ui_press(mapper, "ai/recall")
t.run_ticks(2)
assert(t.remote(mapper) == nil, "the playtester can recall to the core")
local again = t.post_playtest(mapper, workshop_map, "ai")
assert(again.accepted, `the current AI may repost as AI: {again.reason}`)
local returned = t.post_playtest(mapper, MEDIC_ONLY, "medic")
assert(returned.accepted, `the mapper can change jobs again: {returned.reason}`)
t.run_seconds(1)
assert(t.ui(mapper, "station_ai") == nil, "leaving the AI role closes the private console")
