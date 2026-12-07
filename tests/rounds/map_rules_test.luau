-- The fallback-spawn map rule both modes answer `map.validate` with,
-- driven as a pure module with synthetic payloads.
local rules = t.content_module("rounds/map_rules") :: any

local function keyed(key: string): any
    return key
end

local function spawn(index: number, props: { [string]: any }): any
    local properties = {}
    for key, value in pairs(props) do
        table.insert(properties, { key = key, value = value })
    end
    return {
        reference = { level_index = 0, kind = "structure", index = index },
        at = { x = 1, y = 1 },
        id = "player_spawn",
        properties = properties,
    }
end

local function payload(placements: { any }, prior: { any }?): any
    return {
        name = "rule",
        mode = "space_station",
        environment = "still",
        levels = {},
        placements = placements,
        diagnostics = prior or {},
    }
end

-- No fallback marker refuses the whole map, and prior rows are kept.
local prior = { severity = "warning", message = "earlier" }
local rows = rules.fallback_spawn_rows(payload({ spawn(0, { jobs = "medic" }) }, { prior }), keyed)
assert(rows ~= nil and #rows == 2, "a map without a fallback spawn is refused")
assert(rows[1] == prior, "an earlier transform's rows stay first")
assert(rows[2].message == rules.NO_FALLBACK_SPAWN and rows[2].placement == nil, "the row is map-wide")

-- A fallback weighted 0 is never chosen; the row names its weight.
rows = rules.fallback_spawn_rows(payload({ spawn(3, { fallback = true, weight = 0 }) }), keyed)
assert(rows ~= nil and #rows == 1, "a weight-0 fallback is refused")
assert(rows[1].message == rules.UNWEIGHTED_FALLBACK, "the weight row")
assert(rows[1].placement.index == 3 and rows[1].property == "weight", "it points at the weight")

-- A fallback with a malformed or unknown filter is unusable at runtime, so
-- map validation refuses a map whose only fallbacks carry invalid filters.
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
assert(rows ~= nil and #rows == 1, "malformed-filter fallbacks are refused")
assert(rows[1].message == rules.NO_FALLBACK_SPAWN, "no usable fallback row")

-- A usable fallback accepts the map and leaves the answer unchanged.
rows = rules.fallback_spawn_rows(payload({ spawn(0, { fallback = true }) }), keyed)
assert(rows == nil, "a fallback spawn accepts the map")
rows = rules.fallback_spawn_rows(payload({ spawn(0, { fallback = true, jobs = "engineering" }) }), keyed)
assert(rows == nil, "a category-filtered fallback spawn accepts the map")
