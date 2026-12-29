-- Run both modes' map rules with authored placements and plain message keys.
local rules = t.content_module("rounds/map_rules") :: any
local config = t.content_module("crew/roles") :: any
local roster = config.list :: { PlaytestRole }

local function keyed(key: string): string
    return key
end

local function at(
    index: number,
    id: string,
    x: number,
    y: number,
    state: string?,
    level: number?
): MapValidationPlacement
    return {
        reference = { level_index = level or 0, kind = "structure", index = index },
        at = { x = x, y = y },
        id = id,
        state = state,
        properties = {},
    }
end

local function spawn(index: number, props: { [string]: unknown }, x: number?): MapValidationPlacement
    local placed = at(index, "player_spawn", x or 1, 1)
    local properties = placed.properties
    for key, value in props do
        properties[#properties + 1] = { key = key, value = value }
    end
    return placed
end

local function payload(placements: { MapValidationPlacement }, prior: { any }?): MapValidatePayload
    return {
        name = "rule",
        mode = "space_station",
        environment = "still",
        levels = {},
        placements = placements,
        playtest_roles = {},
        diagnostics = prior or {},
    }
end

-- Space Station can place its fallback job on unmarked ground.
local prior = { severity = "warning", message = "earlier" }
local rows = rules.fallback_spawn_rows(payload({ spawn(0, { jobs = "medic" }) }, { prior }), keyed)
assert(rows ~= nil and #rows == 2 and rows[2].severity == "warning", "a missing station fallback warns")
assert(rows[1] == prior, "an earlier transform's rows stay first")
assert(rows[2].message == rules.NO_FALLBACK_SPAWN and rows[2].placement == nil, "the row is map-wide")

-- One for the arrivals ship is no fallback: the ship can be away.
rows = rules.fallback_spawn_rows(payload({ spawn(1, { fallback = true, arrivals = true }) }), keyed)
assert(rows ~= nil and rows[1].message == rules.NO_FALLBACK_SPAWN, "an arrivals marker is no fallback")

-- A fallback weighted 0 is never chosen. The row names its weight.
local unweighted = payload({ spawn(3, { fallback = true, weight = 0 }) })
rows = rules.fallback_spawn_rows(unweighted, keyed)
assert(rows ~= nil and #rows == 1 and rows[1].severity == "warning", "a weight-0 station fallback warns")
assert(rows[1].message == rules.UNWEIGHTED_FALLBACK, "the weight row")
assert(rows[1].placement.index == 3 and rows[1].property == "weight", "it points at the weight")
unweighted.mode = "free_build"
rows = rules.fallback_spawn_rows(unweighted, keyed)
assert(
    rows ~= nil and rows[1].severity == "error" and rows[1].message == rules.UNWEIGHTED_FALLBACK,
    "unassigned builders need a positive-weight fallback"
)

-- A malformed or unknown filter makes the marker unusable at runtime.
rows = rules.fallback_spawn_rows(
    payload({
        spawn(1, { fallback = true, jobs = "not_a_job" }),
        spawn(2, { fallback = true, jobs = "medic," }),
        spawn(3, { fallback = true, jobs = "medic,medic" }),
        spawn(4, { fallback = true, roles = "bad role!" }),
        spawn(5, { fallback = true, roles = "crew,crew" }),
    }),
    keyed
)
assert(rows ~= nil and #rows == 1 and rows[1].severity == "warning", "malformed filters leave no fallback")
assert(rows[1].message == rules.NO_FALLBACK_SPAWN, "no usable fallback row")

-- A general fallback must be open to every human job in the mode.
rows = rules.fallback_spawn_rows(payload({ spawn(0, { fallback = true }) }), keyed)
assert(rows == nil, "a fallback spawn accepts the map")
local crew = payload({ spawn(0, { fallback = true, roles = "crew" }) })
assert(rules.fallback_spawn_rows(crew, keyed) == nil, "crew is the station's mode role")
crew.mode = "free_build"
rows = rules.fallback_spawn_rows(crew, keyed)
assert(
    rows ~= nil and rows[1].severity == "error" and rows[1].message == rules.NO_FALLBACK_SPAWN,
    "builders cannot use a crew fallback"
)
local filtered = payload({
    spawn(0, { fallback = true, jobs = "engineering" }),
    spawn(1, { jobs = "medic", roles = "crew" }),
    spawn(2, { jobs = "captain", roles = "builder" }),
    spawn(3, { jobs = "security", weight = 0 }),
    spawn(4, { jobs = "assistant", arrivals = true }),
})
rows = rules.fallback_spawn_rows(filtered, keyed)
assert(rows ~= nil and rows[1].message == rules.NO_FALLBACK_SPAWN, "one category cannot cover every job")

-- The picker and the decision on a submitted role must agree, even when
-- ordinary map validation reports a missing fallback.
local function expect_roles(ev: MapValidatePayload, expected: { string }): ()
    local options: { PlaytestRole } = rules.playtest_roles(ev)
    assert(
        #options == #expected,
        `expected {table.concat(expected, ", ")} in {ev.mode}, got {#options} roles`
    )
    for _, role in roster do
        ev.playtest_role = role.id
        local errors = rules.fallback_spawn_rows(ev, keyed, options)
        local index = table.find(expected, role.id)
        if index then
            local option = options[index]
            assert(option.id == role.id and option.label == role.label, `picker row for {role.id}`)
            assert(errors == nil, `the map admits the offered {role.id}`)
        else
            assert(
                errors ~= nil and #errors == 1 and errors[1].severity == "error"
                    and errors[1].message == rules.NO_ROLE_SPAWN,
                `an unlisted {role.id} is refused`
            )
        end
    end
    ev.playtest_role = nil
end

local empty = payload({})
expect_roles(empty, { "assistant" })
rows = rules.fallback_spawn_rows(empty, keyed)
assert(
    rows ~= nil and rows[1].severity == "warning" and rows[1].message == rules.NO_FALLBACK_SPAWN,
    "the station warns about a markerless map and lets the fallback try to find safe ground"
)
empty.mode = "free_build"
expect_roles(empty, { "assistant" })
rows = rules.fallback_spawn_rows(empty, keyed)
assert(
    rows ~= nil and rows[1].severity == "error" and rows[1].message == rules.NO_FALLBACK_SPAWN,
    "a markerless map supports the selected assistant but cannot place an unassigned builder"
)
-- This spec's pure modules share one roster. Change the one setting
-- and check both the picker and the decision on each submitted role.
local default = config.fallback
config.fallback = "engineer"
expect_roles(payload({}), { "engineer" })
config.fallback = ""
local disabled = payload({})
expect_roles(disabled, {})
rows = rules.fallback_spawn_rows(disabled, keyed)
assert(rows ~= nil and rows[1].severity == "error", "a disabled fallback requires an authored point")
config.fallback = default

expect_roles(filtered, { "assistant", "engineer", "medic" })
filtered.mode = "free_build"
expect_roles(filtered, { "assistant", "captain", "engineer" })
local general = payload({ spawn(0, { fallback = true }) })
expect_roles(
    general,
    { "assistant", "captain", "engineer", "medic", "security", "research_director", "scientist" }
)
general.playtest_role = "not_a_job"
rows = rules.fallback_spawn_rows(general, keyed)
assert(rows ~= nil and rows[1].message == rules.NO_ROLE_SPAWN, "a fallback cannot invent a job")

-- Even a sole network box needs an eligible AI marker on its own tile.
local host = at(0, "access_point", 1, 1)
host.properties = { { key = "device_link_1", value = "network_card" } }
local ai = spawn(1, { jobs = "ai", roles = "crew" })
local other = at(2, "apn", 2, 1)
local second_ai = spawn(3, { jobs = "ai" }, 2)
local captain = spawn(4, { jobs = "captain" })
expect_roles(payload({ host, ai, other, captain }), { "assistant", "captain", "ai" })
expect_roles(payload({ other, second_ai }), { "assistant", "ai" })
expect_roles(payload({ host, ai, other, second_ai, captain }), { "assistant", "captain" })
expect_roles(payload({ host, ai, at(2, "apn", 1, 1) }), { "assistant" })
expect_roles(payload({ ai, at(0, "apn", 1, 1, nil, 1) }), { "assistant" })
local unfitted = at(0, "access_point", 1, 1)
unfitted.properties = { { key = "device_link_1", value = "" } }
expect_roles(payload({ unfitted, ai }), { "assistant" })
local restricted = payload({
    host,
    spawn(1, { jobs = "silicon" }),
    spawn(2, { jobs = "ai", weight = 0 }),
    spawn(3, { jobs = "ai", roles = "builder" }),
    spawn(4, { jobs = "ai", fallback = true }),
    spawn(5, { jobs = "ai", arrivals = true }),
    spawn(6, { jobs = "medic,unknown" }),
    spawn(7, { jobs = "captain" }),
})
expect_roles(restricted, { "assistant", "captain" })
restricted.mode = "free_build"
expect_roles(restricted, { "assistant", "captain", "ai" })

-- A berth console wants its berth to itself, and its gate on the next tile.
local door = at(0, "airlock", 5, 5)
assert(#rules.berth_rows(payload({ door, at(1, "berth_console", 6, 5, "apron_a") }), keyed) == 0, "a gate beside it will do")
assert(#rules.berth_rows(payload({ at(1, "berth_console", 5, 6, "apron_c"), at(2, "stationary_tank", 5, 5) }), keyed) == 0)
rows = rules.berth_rows(payload({ door, at(1, "berth_console", 6, 5, "apron_a"), at(2, "berth_console", 4, 5, "apron_a") }), keyed)
assert(#rows == 1 and rows[1].message == rules.SAME_BERTH and rows[1].placement.index == 2, "the second one is named")
rows = rules.berth_rows(payload({ door, at(1, "berth_console", 7, 5, "apron_a"), at(2, "berth_console", 6, 5, "terminal_a", 1) }), keyed)
assert(#rows == 2 and rows[1].message == rules.NO_GATE and rows[2].message == rules.NO_GATE, "nor is a door on another level beside it")
assert(rows[1].severity == "warning", "the map plays without its ships")
