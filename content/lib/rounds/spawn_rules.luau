-- The same spawn filters apply to authored placements and live markers.
local roles = require("@lib/crew/roles")

local spawn_rules = {}

export type Openings = {
    available: { [string]: boolean },
    ai_markers: { [string]: boolean }?,
    hosts: { [string]: number },
}

local MAX_WEIGHT = 1000000
local EMPTY_FILTER: { string } = {}
table.freeze(EMPTY_FILTER)

-- A malformed list makes the entire marker unusable.
local function parse_filter(value: unknown, known: { [string]: boolean }?): { string }?
    if value == nil or value == "" then
        return EMPTY_FILTER
    end
    if type(value) ~= "string" then
        return nil
    end
    local result: { string } = {}
    local seen: { [string]: boolean } = {}
    for raw in (value .. ","):gmatch("([^,]*),") do
        local token = assert(raw:match("^%s*(.-)%s*$"))
        if not token:match("^[a-z0-9_]+$") or (known and not known[token]) or seen[token] then
            return nil
        end
        seen[token] = true
        result[#result + 1] = token
    end
    return result
end

function spawn_rules.weight(value: unknown): number
    if value == nil then
        return 1
    end
    if type(value) == "number" and value > 0 and value <= MAX_WEIGHT then
        return value
    end
    return 0
end

-- A mode supplies crew or builder separately from the job in the admission tag.
function spawn_rules.jobs(raw_jobs: unknown, raw_roles: unknown, mode_role: string): { string }?
    local filter = parse_filter(raw_roles, nil)
    if filter == nil or (#filter > 0 and not table.find(filter, mode_role)) then
        return nil
    end
    return parse_filter(raw_jobs, roles.job_filter_tokens)
end

-- Job, category, general, then bare fallback. No tier can override a filter.
function spawn_rules.rank(jobs: { string }, job: string?, fallback: boolean): number?
    if job == "ai" then
        return if not fallback and table.find(jobs, job) then 3 else nil
    end
    if #jobs == 0 then
        return if fallback then 0 else 1
    end
    if job ~= nil then
        if table.find(jobs, job) then
            return 3
        end
        local category = roles.category_by_id[job]
        if category ~= nil and table.find(jobs, category) then
            return 2
        end
    end
    return nil
end

function spawn_rules.openings(): Openings
    local available: { [string]: boolean } = {}
    if roles.fallback ~= "" then
        available[roles.fallback] = true
    end
    return { available = available, ai_markers = nil, hosts = {} }
end

-- AI markers need a matching host before they open a slot.
function spawn_rules.offer(
    openings: Openings,
    jobs: { string },
    fallback: boolean,
    key: string,
    human_point: boolean?
): ()
    for _, spec in roles.list do
        local id = spec.id
        if not openings.available[id] and spawn_rules.rank(jobs, id, fallback) ~= nil then
            if id == "ai" then
                local marked: { [string]: boolean } = openings.ai_markers or {}
                marked[key] = true
                openings.ai_markers = marked
            elseif human_point ~= false then
                openings.available[id] = true
            end
        end
    end
end

-- Count each fitted box once, even when several markers name the same tile.
function spawn_rules.host(openings: Openings, key: string): ()
    openings.hosts[key] = (openings.hosts[key] or 0) + 1
end

function spawn_rules.ai_host(openings: Openings): string?
    local marked = openings.ai_markers
    if marked == nil then
        return nil
    end
    local selected: string? = nil
    for key in marked do
        local count = openings.hosts[key]
        if count ~= nil then
            if count ~= 1 or selected ~= nil then
                return nil
            end
            selected = key
        end
    end
    return selected
end

return table.freeze(spawn_rules)
