-- Scored spawn choice: exact job beats category beats general, a
-- named role beats an unnamed one, an unused point beats a used
-- one, and the fallback-attributed marker answers only when
-- nothing better fits. Positions are what the bodies report.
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

-- A role tag scores only when it is not the mode's default role:
-- roles=crew on a general marker does not outrank an exact-job
-- marker in the station round, where crew is everyone's role. A
-- non-default role (an antagonist) rides the same tier when
-- something stamps it.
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

-- Unused first counts round-start draws only: two players in one
-- round-start cohort spread across unused points even against a
-- million-to-one weight bias, while respawns and late-joins after
-- `round.start` draw by weight without consuming or being forced by
-- round-start unused tracking.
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

-- In Free Build (`round.start` fires on boot), respawning does not mark
-- tiles as round-start-used or get forced off the weighted point.
t.world(WEIGHTED_PAIR, 0, "free_build")
local builder = t.join()
local bx, _ = t.pos(builder)
assert(bx == 1, "initial Free Build spawn takes the high-weight point")
t.set_health(builder, { oxy = 500 })
t.respawn(builder)
local rx, _ = t.pos(builder)
assert(rx == 1, "Free Build respawn does not consume round-start unused tracking")

-- In Space Station, once `round.start` has fired, a death-and-rejoin
-- respawn is not forced onto the low-weight point by the round-start
-- `used` set.
t.world(WEIGHTED_PAIR, 0, "space_station")
local starter = t.join("assistant")
local stx, _ = t.pos(starter)
assert(stx == 1, "single round-start draw takes the high-weight point")
t.set_health(starter, { oxy = 500 })
t.respawn(starter)
t.ui_press(starter, "job/assistant")
t.run_ticks(1)
local rjx, _ = t.pos(starter)
assert(rjx == 1, "post-round-start respawn draws by weight rather than round-start unused")

-- Fallback last: a bare fallback marker never enters the general tier
-- (even at a million-to-one weight over a normal general marker), a job
-- nothing fits lands on the fallback-attributed marker, a fallback with
-- a malformed filter is rejected as unusable, and with no usable
-- fallback the join is refused outright.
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
            ],
        ),
    ],
)]==],
    LEGEND
)

t.world(FALLBACK, 0, "space_station")
local security = t.join("security")
x, y = t.pos(security)
assert(x == 3 and y == 1, "no fit lands on the fallback marker, not a filtered one")

local MALFORMED_FALLBACK = string.format(
    [==[(
    name: "spawn choice malformed fallback",
%s
    levels: [
        (
            rows: ["##############", "#............#", "##############"],
            structures: [
                (2, 1, "player_spawn", { "jobs": "not_a_job", "fallback": true }),
                (3, 1, "player_spawn", { "jobs": "medic,", "fallback": true }),
                (4, 1, "player_spawn", { "roles": "bad role!", "fallback": true }),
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
for _, option in ipairs(roles.job_filter_options) do
    assert(not option_seen[option], "duplicate job filter option: " .. tostring(option))
    assert(roles.job_filter_tokens[option] == true, "unknown job filter option: " .. tostring(option))
    option_seen[option] = true
end
assert(#roles.list > 0, "crew roles roster is non-empty")
for _, spec in ipairs(roles.list) do
    assert(
        type(spec.category) == "string" and spec.category:match("^[a-z0-9_]+$") ~= nil,
        "crew role declares a valid category: " .. tostring(spec.id)
    )
    assert(roles.category_by_id[spec.id] == spec.category, "category_by_id agrees with role spec")
    assert(roles.job_filter_tokens[spec.id] == true, "job id is in job_filter_tokens")
    assert(roles.job_filter_tokens[spec.category] == true, "job category is in job_filter_tokens")
    assert(option_seen[spec.id] == true, "job id is in job_filter_options")
    assert(option_seen[spec.category] == true, "job category is in job_filter_options")
end

