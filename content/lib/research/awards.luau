-- Departmental research point awards: routes departmental activity points to
-- the first live powered research core on the event's map instance via
-- `core.reachable_cores(site)`, enforces deterministic string-keyed per-target
-- and per-shift point caps, accumulates high-frequency loop work into whole
-- threshold deposits, and notifies actors at most once per shift when no core
-- is reachable.
local core = require("@lib/research/core")
local tree = require("@lib/research/tree")
local tuning = require("@lib/research/tuning")

local awards = {}

export type GrantOptions = {
    actor: Handle?,
    site: TileAddress?,
    target_key: string?,
    delta: number?,
}

export type GrantRefusal =
    "unknown_source"
    | "invalid_amount"
    | "capped"
    | "no_core"
    | "below_threshold"

-- Deterministic string-keyed per-shift ledgers (cleared on `round.bootstrap`).
local shift_used: { [string]: number } = {}
local target_used: { [string]: number } = {}
local progress_accum: { [string]: number } = {}
local told_no_core: { [string]: boolean } = {}
local defined = false

local function is_positive_whole(value: unknown): boolean
    if type(value) ~= "number" then
        return false
    end
    local num = value :: number
    return num == num and num > 0 and num < math.huge and num % 1 == 0
end

local function is_positive_finite(value: unknown): boolean
    if type(value) ~= "number" then
        return false
    end
    local num = value :: number
    return num == num and num > 0 and num < math.huge
end

local function target_bucket(source_id: string, target_key: string?): string?
    if target_key == nil or target_key == "" then
        return nil
    end
    return source_id .. "|" .. target_key
end

local function remaining_cap(
    spec: tuning.AwardSpec,
    source_id: string,
    bucket: string?
): number
    local shift_left = spec.per_shift_cap - (shift_used[source_id] or 0)
    if shift_left <= 0 then
        return 0
    end
    local target_cap = spec.per_target_cap
    if target_cap ~= nil and bucket ~= nil then
        local target_left = target_cap - (target_used[bucket] or 0)
        if target_left <= 0 then
            return 0
        end
        return if target_left < shift_left then target_left else shift_left
    end
    return shift_left
end

local function actor_notice_key(actor: Handle): string
    local mind = actor.mind
    if mind ~= nil then
        local player = mind.player
        if player ~= nil and type(player.key) == "string" and player.key ~= "" then
            return "player:" .. player.key
        end
    end
    return "entity:" .. tostring(actor)
end

local function notify_no_core_once(actor: Handle?): ()
    if actor == nil or not actor.alive then
        return
    end
    local key = actor_notice_key(actor)
    if told_no_core[key] then
        return
    end
    told_no_core[key] = true
    sim.message.send({
        recipient = actor,
        message = sim.msg(tuning.AWARDS_NO_CORE_KEY, {}),
    })
end

function awards.reset(): ()
    table.clear(shift_used)
    table.clear(target_used)
    table.clear(progress_accum)
    table.clear(told_no_core)
end

function awards.define(): ()
    tree.define_messages()
    if defined then
        return
    end
    defined = true
    sim.handle("round.bootstrap", { kind = "react" }, awards.reset)
end

function awards.spec(source_id: string): tuning.AwardSpec?
    return tuning.AWARDS[source_id]
end

function awards.shift_total(source_id: string): number
    return shift_used[source_id] or 0
end

function awards.target_total(source_id: string, target_key: string): number
    local bucket = target_bucket(source_id, target_key)
    if bucket == nil then
        return 0
    end
    return target_used[bucket] or 0
end

-- Grant departmental points for a discrete event in `tuning.AWARDS`.
function awards.grant(source_id: string, opts: GrantOptions?): (boolean, string?)
    local spec = tuning.AWARDS[source_id]
    if spec == nil then
        return false, "unknown_source"
    end
    local currency_id = tuning.CURRENCY_IDS[spec.dept]
    if currency_id == nil then
        return false, "unknown_source"
    end
    local actor = if opts ~= nil then opts.actor else nil
    local site = if opts ~= nil then opts.site else nil
    local target_key = if opts ~= nil then opts.target_key else nil
    local requested: unknown = if opts ~= nil and opts.delta ~= nil then opts.delta else spec.amount
    if not is_positive_whole(requested) then
        return false, "invalid_amount"
    end
    local bucket = target_bucket(source_id, target_key)
    local cap_left = remaining_cap(spec, source_id, bucket)
    if cap_left <= 0 then
        return false, "capped"
    end
    local wanted = requested :: number
    local grant_amount = if wanted < cap_left then wanted else cap_left
    local cores = core.reachable_cores(site)
    local target_core = cores[1]
    if target_core == nil then
        notify_no_core_once(actor)
        return false, "no_core"
    end
    local refusal = core.deposit_points(target_core, currency_id, grant_amount)
    if refusal ~= nil then
        return false, refusal
    end
    shift_used[source_id] = (shift_used[source_id] or 0) + grant_amount
    if bucket ~= nil then
        target_used[bucket] = (target_used[bucket] or 0) + grant_amount
    end
    return true, nil
end

-- Accumulate continuous or batched work (joules, moles, liters) and deposit
-- whole point chunks only when `spec.threshold` is crossed.
function awards.record_progress(
    source_id: string,
    work: number,
    opts: GrantOptions?
): (boolean, string?)
    local spec = tuning.AWARDS[source_id]
    if spec == nil then
        return false, "unknown_source"
    end
    local threshold = spec.threshold
    if threshold == nil or threshold <= 0 or not is_positive_finite(work) then
        return false, "invalid_amount"
    end
    local actor = if opts ~= nil then opts.actor else nil
    local site = if opts ~= nil then opts.site else nil
    local target_key = if opts ~= nil then opts.target_key else nil
    local bucket = target_bucket(source_id, target_key)
    local progress_key = bucket or source_id
    local cap_left = remaining_cap(spec, source_id, bucket)
    if cap_left <= 0 then
        progress_accum[progress_key] = nil
        return false, "capped"
    end
    local total = (progress_accum[progress_key] or 0) + work
    local chunks = total // threshold
    if chunks < 1 then
        progress_accum[progress_key] = total
        return false, "below_threshold"
    end
    local remainder = total - chunks * threshold
    if remainder < 0 then
        remainder = 0
    end
    local wanted = chunks * spec.amount
    local grant_delta = if wanted < cap_left then wanted else cap_left
    local ok, reason = awards.grant(source_id, {
        actor = actor,
        site = site,
        target_key = target_key,
        delta = grant_delta,
    })
    if ok then
        if remaining_cap(spec, source_id, bucket) <= 0 then
            progress_accum[progress_key] = nil
        else
            progress_accum[progress_key] = remainder
        end
        return true, nil
    end
    if reason == "capped" then
        progress_accum[progress_key] = nil
    elseif reason == "no_core" then
        progress_accum[progress_key] = remainder
    else
        progress_accum[progress_key] = total
    end
    return false, reason
end

return table.freeze(awards)
