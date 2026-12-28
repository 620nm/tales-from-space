-- Spawn choice ranks eligible markers by job, category, general point,
-- then bare fallback. The players' positions reveal the selected tier.
local LEGEND = [[
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },]]

local EXACT = string.format(
    [==[(
    name: "spawn choice exactness",
%s
    levels: [
        (
            rows: ["##############", "#............#", "##############"],
            structures: [
                (1, 1, "player_spawn"),
                (2, 1, "player_spawn", { "jobs": "engineer" }),
                (3, 1, "player_spawn", { "jobs": "medical" }),
                (4, 1, "player_spawn", { "jobs": "silicon" }),
                (5, 1, "player_spawn", { "jobs": "ai" }),
                (4, 1, "access_point", { "device_link_1": "network_card" }),
                (5, 1, "access_point", { "device_link_1": "network_card" }),
            ],
        ),
    ],
)]==],
    LEGEND
)

t.world(EXACT, 0, "space_station")
local engineer = t.join("engineer")
local x, y = t.pos(engineer)
assert(x == 2 and y == 1, "the exact job lands on its own marker")
local medic = t.join("medic")
x, y = t.pos(medic)
assert(x == 3 and y == 1, "with no medic marker, the medical category answers")
local assistant = t.join("assistant")
x, y = t.pos(assistant)
assert(x == 1 and y == 1, "with neither, the general marker answers")
local station_ai = t.join("ai")
x, y = t.pos(station_ai)
assert(x == 5 and y == 1, "only the explicitly marked host admits the AI")
assert(assert(t.body(station_ai)).plan == "station_ai", "AI admission uses the role's body plan")

-- A mode role filters a marker without increasing its priority.
local ROLED = string.format(
    [==[(
    name: "spawn choice role",
%s
    levels: [
        (
            rows: ["##############", "#............#", "##############"],
            structures: [
                (1, 1, "player_spawn", { "roles": "crew" }),
                (2, 1, "player_spawn", { "jobs": "engineer" }),
            ],
        ),
    ],
)]==],
    LEGEND
)

t.world(ROLED, 0, "space_station")
local station_engineer = t.join("engineer")
x, y = t.pos(station_engineer)
assert(x == 2 and y == 1, "the exact job beats a default-role-tagged general marker")

-- Unused and unoccupied first, all round: two players in one cohort
-- spread across unused points even against a million-to-one weight
-- bias, and a later distinct joiner (or a respawn) is likewise not
-- stacked onto a point already given out while a free one exists.
local WEIGHTED_PAIR = string.format(
    [==[(
    name: "spawn choice unused",
%s
    levels: [
        (
            rows: ["##############", "#............#", "##############"],
            structures: [
                (1, 1, "player_spawn", { "weight": 1000000 }),
                (2, 1, "player_spawn", { "weight": 1 }),
            ],
        ),
    ],
)]==],
    LEGEND
)

t.world(WEIGHTED_PAIR, 0, "space_station")
local first = t.connect()
local second = t.connect()
assert(t.prepare(first, { name = "First Crew", choices = { ranked = { "assistant" }, fallback = false } }))
assert(t.prepare(second, { name = "Second Crew", choices = { ranked = { "assistant" }, fallback = false } }))
assert(t.ready(first))
assert(t.ready(second))
t.preparation_steps(120 * t.tick_hz())
local fx, _ = t.pos(first)
local sx, _ = t.pos(second)
assert(fx ~= sx, "the second round-start cohort draw takes the unused point")

-- In Free Build every spawn is post-start: a second joiner still
-- spreads to the unused point despite the weight bias.
t.world(WEIGHTED_PAIR, 0, "free_build")
local builder = t.join()
local bx, _ = t.pos(builder)
assert(bx == 1, "initial Free Build spawn takes the high-weight point")
local second_builder = t.join()
local rx, _ = t.pos(second_builder)
assert(rx == 2, "post-start joiner takes the unused point, not the occupied weighted one")

-- In Space Station, a distinct late joiner after `round.start`
-- likewise spreads while the first body stands on the weighted point.
t.world(WEIGHTED_PAIR, 0, "space_station")
local starter = t.join("assistant")
local stx, _ = t.pos(starter)
assert(stx == 1, "single round-start draw takes the high-weight point")
local late = t.join("assistant")
local rjx, _ = t.pos(late)
assert(rjx == 2, "post-start joiner takes the unused point while the weighted one is occupied")

-- A blocked high-weight marker never answers: the clear low-weight
-- marker takes the joiner instead of the engine refusing the spawn.
local BLOCKED_PAIR = string.format(
    [==[(
    name: "spawn choice blocked",
%s
    levels: [
        (
            rows: ["##############", "#............#", "##############"],
            structures: [
                (2, 0, "player_spawn", { "weight": 1000000 }),
                (1, 1, "player_spawn", { "weight": 1 }),
            ],
        ),
    ],
)]==],
    LEGEND
)

t.world(BLOCKED_PAIR, 0, "free_build")
local unblocked = t.join()
local ux, uy = t.pos(unblocked)
assert(ux == 1 and uy == 1, "the clear marker answers when the weighted one is inside a wall")

-- A bare fallback stays behind a normal general marker, even at a
-- million-to-one weight. A filtered fallback still enforces both filters.
local GENERAL_OVER_FALLBACK = string.format(
    [==[(
    name: "spawn choice general beats fallback",
%s
    levels: [
        (
            rows: ["##############", "#............#", "##############"],
            structures: [
                (1, 1, "player_spawn", { "weight": 1 }),
                (2, 1, "player_spawn", { "weight": 1000000, "fallback": true }),
            ],
        ),
    ],
)]==],
    LEGEND
)

t.world(GENERAL_OVER_FALLBACK, 0, "space_station")
local general_assistant = t.join("assistant")
x, y = t.pos(general_assistant)
assert(x == 1 and y == 1, "a bare fallback marker stays out of the general tier")

local FALLBACK = string.format(
    [==[(
    name: "spawn choice fallback",
%s
    levels: [
        (
            rows: ["##############", "#............#", "##############"],
            structures: [
                (2, 1, "player_spawn", { "jobs": "medic" }),
                (3, 1, "player_spawn", { "jobs": "engineer", "fallback": true }),
                (4, 1, "player_spawn", { "roles": "builder", "fallback": true }),
            ],
        ),
    ],
)]==],
    LEGEND
)

t.world(FALLBACK, 0, "space_station")
local fallback_engineer = t.join("engineer")
x, y = t.pos(fallback_engineer)
assert(x == 3 and y == 1, "a filtered fallback admits its own job")
local security_seated = pcall(t.join, "security")
assert(not security_seated, "security cannot use either an engineer or a builder fallback")

local MALFORMED_FALLBACK = string.format(
    [==[(
    name: "spawn choice malformed fallback",
%s
    levels: [
        (
            rows: ["##############", "#............#", "##############"],
            structures: [
                (2, 1, "player_spawn", { "jobs": "not_a_job", "fallback": true }),
                (3, 1, "player_spawn", { "jobs": "medic,unknown_dept", "fallback": true }),
            ],
        ),
    ],
)]==],
    LEGEND
)

t.world(MALFORMED_FALLBACK, 0, "space_station")
local bad_fallback_seated = pcall(function()
    return t.join("security")
end)
assert(not bad_fallback_seated, "a fallback marker with a malformed filter is rejected as unusable")

local NO_FALLBACK = string.format(
    [==[(
    name: "spawn choice no fallback",
%s
    levels: [
        (
            rows: ["##############", "#............#", "##############"],
            structures: [
                (2, 1, "player_spawn", { "jobs": "medic" }),
            ],
        ),
    ],
)]==],
    LEGEND
)

t.world(NO_FALLBACK, 0, "space_station")
local seated = pcall(function()
    return t.join("security")
end)
assert(not seated, "with no fallback authored, an unfit join is refused")

-- Single source of truth: every crew role declares a valid category and
-- feeds both the filter token set and the editor/placement option list.
local roles = t.content_module("crew/roles") :: any
local option_seen: { [string]: boolean } = {}
for _, option in roles.job_filter_options do
    assert(not option_seen[option], "duplicate job filter option: " .. tostring(option))
    assert(roles.job_filter_tokens[option] == true, "unknown job filter option: " .. tostring(option))
    option_seen[option] = true
end
assert(#roles.list > 0, "crew roles roster is non-empty")
for _, spec in roles.list do
    local category: unknown = spec.category
    assert(
        type(category) == "string" and string.match(category, "^[a-z0-9_]+$") ~= nil,
        "crew role declares a valid category: " .. tostring(spec.id)
    )
    assert(roles.category_by_id[spec.id] == spec.category, "category_by_id agrees with role spec")
    assert(roles.job_filter_tokens[spec.id] == true, "job id is in job_filter_tokens")
    assert(roles.job_filter_tokens[spec.category] == true, "job category is in job_filter_tokens")
    assert(type(spec.body) == "string" and #spec.body > 0, "job role selects a body plan")
    assert(option_seen[spec.id] == true, "job id is in job_filter_options")
    assert(option_seen[spec.category] == true, "job category is in job_filter_options")
end

