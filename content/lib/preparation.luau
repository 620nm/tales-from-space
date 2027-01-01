-- Round preparation policy: one seeded order, then fair preference passes.
-- The map supplies eligible jobs and, on a shuttle start, a shared supply
-- of human seats. The allocator returns one row per candidate.
local arrivals = require("@lib/shuttles/arrivals")
local join_board = require("@lib/crew/join_board")
local map_markers = require("@lib/map_markers")
local roles = require("@lib/crew/roles")

local preparation = {}

type Capacity = { slots: { [string]: number }, harnesses: number? }

local MAX_RANKED_CHOICES = 64
local MAX_CHOICE_ID_BYTES = 64

-- A full ship still owns the cohort. Only known absence permits ground spawns.
function preparation.placement(harnesses: number?, surveyed: boolean): ("ground" | "shuttle")?
    if not surveyed then
        return nil
    end
    return if harnesses == nil then "ground" else "shuttle"
end

local function capacity(count: number, fallback_demand: number): Capacity?
    local join = sim.join_instance()
    local harnesses, surveyed = arrivals.cohort_capacity(join)
    local placement = preparation.placement(harnesses, surveyed)
    if not placement then
        return nil
    end
    local available = map_markers.available_roles(join, "crew", placement)
    if not available then
        return nil
    end
    local slots: { [string]: number } = {}
    for _, spec in roles.list do
        if available[spec.id] then
            slots[spec.id] = spec.cap or count
        end
    end
    local fallback = roles.fallback
    if join and placement == "ground" and fallback_demand > 0 and slots[fallback] then
        local reserved = map_markers.reserve_fallback(join, math.min(fallback_demand, slots[fallback]))
        if reserved == nil then
            return nil
        end
        slots[fallback] = reserved
    end
    return { slots = slots, harnesses = harnesses }
end

local function claim(remaining: Capacity, key: string): boolean
    local slots = remaining.slots[key]
    if slots == nil or slots <= 0 then
        return false
    end
    local harnesses = remaining.harnesses
    if harnesses ~= nil and roles.by_id[key].body == "human" then
        if harnesses <= 0 then
            return false
        end
        remaining.harnesses = harnesses - 1
    end
    remaining.slots[key] = slots - 1
    return true
end

local function shuffled_order(count: number): { number }
    local order = table.create(count) :: { number }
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
            out[#out + 1] = entry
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
    local assignments = table.create(#candidates) :: { AllocationAssignment }
    local ranked_by_candidate = table.create(#candidates) :: { { string } }
    local max_rank = 0
    local fallback = roles.fallback
    local demand = 0

    for index = 1, #candidates do
        local candidate = candidates[index]
        local ranked = ranked_choices(candidate)
        if fallback_consent(candidate) or table.find(ranked, fallback) then
            demand += 1
        end
        ranked_by_candidate[index] = ranked
        max_rank = math.max(max_rank, #ranked)
    end

    -- Shuffle once. Every rank pass keeps this same order, so a candidate's
    -- lower preference never gets an advantage from a second random draw.
    -- Bound the next pass by the first and last unassigned candidates
    -- with another choice. Fallback sees the original shuffled order.
    local remaining = capacity(#candidates, demand)
    if not remaining then
        -- The engine seeds one empty assignment per candidate.
        return { assignments = ev.assignments }
    end
    local order = shuffled_order(#candidates)
    local first = 1
    local last = #order
    local unassigned = #order
    for rank = 1, max_rank do
        local next_first = 0
        local next_last = 0
        for position = first, last do
            local index = order[position]
            if assignments[index] ~= nil then
                continue
            end
            local ranked = ranked_by_candidate[index]
            local key = ranked[rank]
            if key ~= nil and claim(remaining, key) then
                assignments[index] = { kit = key, tag = key }
                unassigned -= 1
            elseif rank < #ranked then
                if next_first == 0 then
                    next_first = position
                end
                next_last = position
            end
        end
        if next_first == 0 then
            break
        end
        first = next_first
        last = next_last
    end

    if unassigned > 0 then
        for _, index in order do
            if assignments[index] == nil then
                if fallback_consent(candidates[index]) and claim(remaining, fallback) then
                    assignments[index] = { kit = fallback, tag = fallback }
                else
                    assignments[index] = {}
                end
            end
        end
    end

    return { assignments = assignments }
end

return preparation
