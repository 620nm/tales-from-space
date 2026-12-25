-- Pure map rules a mode answers `map.validate` with. No `sim`: the caller
-- supplies the keyed-message constructor, so specs load this as a pure
-- content module.
local roles = require("@lib/crew/roles")

local map_rules = {}

-- The largest marker weight the placement schema admits.
map_rules.MAX_WEIGHT = 1000000
local REFUSED: MapValidationSeverity = "error"
map_rules.NO_FALLBACK_SPAWN = "lunatic/tfs:lib.map_markers.no_fallback_spawn"
map_rules.UNWEIGHTED_FALLBACK = "lunatic/tfs:lib.map_markers.unweighted_fallback"
local DOUBTED: MapValidationSeverity = "warning"
map_rules.SAME_BERTH = "lunatic/tfs:lib.map_markers.same_berth"
map_rules.NO_GATE = "lunatic/tfs:lib.map_markers.no_gate"

local function trim(value: string): string
    return assert(value:match("^%s*(.-)%s*$"))
end

-- A malformed list is unusable as a filter. Returning nil makes the whole
-- marker ineligible, so a typo cannot silently widen a spawn pool.
function map_rules.parse_filter(value: unknown, known: { [string]: boolean }?): { string }?
    if type(value) ~= "string" then
        return nil
    end
    if value == "" then
        return {}
    end
    local result: { string } = {}
    local seen: { [string]: boolean } = {}
    for raw in (value .. ","):gmatch("([^,]*),") do
        local token = trim(raw)
        if token == "" then
            return nil
        end
        if not token:match("^[a-z0-9_]+$") then
            return nil
        end
        if known ~= nil and not known[token] then
            return nil
        end
        if seen[token] then
            return nil
        end
        seen[token] = true
        result[#result + 1] = token
    end
    return result
end

-- A placed property's value by key, or nil when the placement omits it.
local function placed_value(placed: MapValidationPlacement, key: string): unknown
    for _, prop in placed.properties do
        if prop.key == key then
            return prop.value
        end
    end
    return nil
end

local function placed_filters_valid(placed: MapValidationPlacement): boolean
    local raw_jobs = placed_value(placed, "jobs")
    if raw_jobs == nil then
        raw_jobs = ""
    end
    local raw_roles = placed_value(placed, "roles")
    if raw_roles == nil then
        raw_roles = ""
    end
    return map_rules.parse_filter(raw_jobs, roles.job_filter_tokens) ~= nil
        and map_rules.parse_filter(raw_roles) ~= nil
end

-- The runtime marker weight (`map_markers` `weight`): absent is 1; a
-- non-number or out-of-range value is 0, never chosen.
local function placed_weight(placed: MapValidationPlacement): number
    local value = placed_value(placed, "weight")
    if value == nil then
        return 1
    end
    if type(value) ~= "number" or value < 0 or value > map_rules.MAX_WEIGHT then
        return 0
    end
    return value
end

-- A map needs a player spawn marked as the general fallback with valid
-- filters and a positive weight, so no joiner is left without a body. Nil
-- when one exists (one for the arrivals ship is none); otherwise the prior rows plus a map-wide row, or one
-- row per fallback marker weighted 0, at its weight.
function map_rules.fallback_spawn_rows(
    ev: MapValidatePayload,
    message: (string) -> Message
): { MapValidationDiagnostic }?
    local unweighted: { MapValidationDiagnostic } = {}
    for _, placed in ev.placements do
        if placed.reference.kind ~= "structure" or placed.id ~= "player_spawn" then
            continue
        end
        if placed_value(placed, "fallback") ~= true or placed_value(placed, "arrivals") == true then
            continue
        end
        if not placed_filters_valid(placed) then
            continue
        end
        if placed_weight(placed) > 0 then
            return nil
        end
        unweighted[#unweighted + 1] = {
            severity = REFUSED,
            message = message(map_rules.UNWEIGHTED_FALLBACK),
            placement = placed.reference,
            property = "weight",
        }
    end
    local rows = table.clone(ev.diagnostics)
    if #unweighted == 0 then
        rows[#rows + 1] = { severity = REFUSED, message = message(map_rules.NO_FALLBACK_SPAWN) }
    end
    for _, row in unweighted do
        rows[#rows + 1] = row
    end
    return rows
end

-- What puts a shuttle's controls offline: two consoles for one berth, or one
-- with no gate door or tank on the tile beside it (docs/SHUTTLE-ROUTES.md). A
-- warning each: the rest of the map plays.
function map_rules.berth_rows(ev: MapValidatePayload, message: (string) -> Message): { MapValidationDiagnostic }
    local gates: { [string]: true } = {}
    local function key(placed: MapValidationPlacement, dx: number, dy: number): string
        return `{placed.reference.level_index}:{placed.at.x + dx}:{placed.at.y + dy}`
    end
    for _, placed in ev.placements do
        if placed.id == "airlock" or placed.id == "stationary_tank" then
            gates[key(placed, 0, 0)] = true
        end
    end
    local rows: { MapValidationDiagnostic } = {}
    local seen: { [string]: true } = {}
    for _, placed in ev.placements do
        if placed.id ~= "berth_console" then
            continue
        end
        local wrong: string? = nil
        local berth = placed.state or ""
        if seen[berth] then
            wrong = map_rules.SAME_BERTH
        elseif not (gates[key(placed, 1, 0)] or gates[key(placed, -1, 0)] or gates[key(placed, 0, 1)] or gates[key(placed, 0, -1)]) then
            wrong = map_rules.NO_GATE
        end
        seen[berth] = true
        if wrong then
            rows[#rows + 1] = { severity = DOUBTED, message = message(wrong), placement = placed.reference }
        end
    end
    return rows
end

return map_rules
