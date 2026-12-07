-- Round preparation policy: one seeded order, then fair preference passes.
-- The native edge supplies only the positional candidates; `roles.list` owns
-- role availability and caps, and the allocator returns one row per candidate
-- (`docs/GAMEMODES.md`).
local join_board = require("@lib/crew/join_board")
local map_markers = require("@lib/map_markers")
local roles = require("@lib/crew/roles")

local preparation = {}

local MAX_RANKED_CHOICES = 64
local MAX_CHOICE_ID_BYTES = 64

local function has_capacity(
    known: { [string]: boolean },
    remaining: { [string]: number },
    key: string
): boolean
    return known[key] == true and (remaining[key] == nil or remaining[key] > 0)
end

local function use_capacity(remaining: { [string]: number }, key: string): ()
    if remaining[key] ~= nil then
        remaining[key] -= 1
    end
end

local function shuffled_order(count: number): { number }
    local order: { number } = {}
    for index = 1, count do
        order[index] = index
    end
    for index = count, 2, -1 do
        local pick = 1 + math.floor(sim.random("preparation.roles") * index)
        order[index], order[pick] = order[pick], order[index]
    end
    return order
end

local function ranked_choices(candidate: AllocationCandidate): { string }
    local choices: unknown = candidate.choices
    if type(choices) ~= "table" then
        return {}
    end
    local raw = (choices :: { [string]: unknown }).ranked
    if type(raw) ~= "table" then
        return {}
    end
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    for index = 1, MAX_RANKED_CHOICES do
        local entry = (raw :: { [number]: unknown })[index]
        if entry == nil then
            break
        end
        if type(entry) == "string" and #entry > 0 and #entry <= MAX_CHOICE_ID_BYTES and not seen[entry] then
            seen[entry] = true
            table.insert(out, entry)
        end
    end
    return out
end

local function fallback_consent(candidate: AllocationCandidate): boolean
    local choices: unknown = candidate.choices
    return type(choices) == "table" and (choices :: { [string]: unknown }).fallback == true
end

-- Allocate only declared preferences. The fallback is a separate pass and
-- requires the player's explicit consent, like tg's overflow job
-- (`code/controllers/subsystem/job.dm:557`).
function preparation.allocate(ev: RoundAllocatePayload): { assignments: { AllocationAssignment } }
    join_board.reset_cohort_claims()
    map_markers.reset_round_start_used()
    local candidates = ev.candidates
    local assignments: { AllocationAssignment } = {}
    local ranked_by_candidate: { { string } } = {}
    local known: { [string]: boolean } = {}
    local remaining: { [string]: number } = {}
    local max_rank = 0

    for index = 1, #candidates do
        assignments[index] = {}
        local ranked = ranked_choices(candidates[index])
        ranked_by_candidate[index] = ranked
        max_rank = math.max(max_rank, #ranked)
    end
    for _, spec in ipairs(roles.list) do
        known[spec.id] = true
        if spec.cap ~= nil then
            remaining[spec.id] = spec.cap
        end
    end

    -- Shuffle once. Every rank pass keeps this same order, so a candidate's
    -- lower preference never gets an advantage from a second random draw.
    local order = shuffled_order(#candidates)
    for rank = 1, max_rank do
        for _, index in ipairs(order) do
            if assignments[index].kit == nil then
                local key = ranked_by_candidate[index][rank]
                if key ~= nil and has_capacity(known, remaining, key) then
                    assignments[index] = { kit = key, tag = key }
                    use_capacity(remaining, key)
                end
            end
        end
    end

    local fallback = roles.fallback
    if has_capacity(known, remaining, fallback) then
        for _, index in ipairs(order) do
            if
                assignments[index].kit == nil
                and fallback_consent(candidates[index])
                and has_capacity(known, remaining, fallback)
            then
                assignments[index] = { kit = fallback, tag = fallback }
                use_capacity(remaining, fallback)
            end
        end
    end

    return { assignments = assignments }
end

return preparation
