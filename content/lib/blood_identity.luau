-- BLOOD IDENTITY: tg's eight human blood types and donor DNA, riding blood.
--
-- The kind (`riders/blood_identity.luau`) carries two fields: `type`, a
-- ref into the `blood_types` roster, and `dna`, a positive integer donor
-- token (or `NO_DONOR_DNA = 0` for synthetic packs). This lib is the one
-- answer beside it: the weights, compatibility, collision-free Mind/body
-- identity assignment, the one writer and the one meet dispatcher.
--
-- tg: /datum/blood_type/human and its eight children
-- (code/modules/mob/living/blood_types.dm:175-240); assignment by
-- random_human_blood_type's weights (code/__HELPERS/mobs.dm:10-22);
-- donor DNA identity (code/datums/dna/dna.dm:249-257).
local blood_identity = {}

export type TransfusionToken = {
    donor: number,
    receiver: number,
    blood_share: number,
}

export type DonorIdentity = {
    key: string,
    name: string,
    blood_type: number,
    dna: number,
    mind: Mind?,
    body_ref: EntityRef?,
}

blood_identity.KIND = "blood_identity"
blood_identity.NO_DONOR_DNA = 0

-- Roster order is tg's weights order (mobs.dm:14-21): o-, o+, a-, a+,
-- b-, b+, ab-, ab+. A rider field holds the 0-based position; these
-- Luau arrays are 1-based, so every crossing subtracts one.
blood_identity.IDS = table.freeze({
    "o_minus",
    "o_plus",
    "a_minus",
    "a_plus",
    "b_minus",
    "b_plus",
    "ab_minus",
    "ab_plus",
})
blood_identity.NAMES = table.freeze({
    "O-",
    "O+",
    "A-",
    "A+",
    "B-",
    "B+",
    "AB-",
    "AB+",
})

-- mobs.dm:14-21, verbatim. Total 98.
local WEIGHTS = table.freeze({ 4, 36, 3, 28, 1, 20, 1, 5 })
local TOTAL_WEIGHT = 0
for _, w in WEIGHTS do
    TOTAL_WEIGHT += w
end

-- Compatible DONORS per receiver, as 0-based roster indices: the types
-- safe to use with people who have this one (blood_types.dm:13).
-- A-: A-, O- (:175-181); A+: A-, A+, O-, O+ (:182-190);
-- B-: B-, O- (:191-196); B+: B-, B+, O-, O+ (:198-205);
-- AB-: A-, B-, AB-, O- (:207-214);
-- AB+: every type (:216-227); O-: O- (:229-233); O+: O-, O+ (:235-240).
local COMPATIBLE: { { number } } = table.freeze({
    table.freeze({ 0 }), -- O-
    table.freeze({ 0, 1 }), -- O+
    table.freeze({ 2, 0 }), -- A-
    table.freeze({ 2, 3, 0, 1 }), -- A+
    table.freeze({ 4, 0 }), -- B-
    table.freeze({ 4, 5, 0, 1 }), -- B+
    table.freeze({ 2, 4, 6, 0 }), -- AB-
    table.freeze({ 2, 3, 4, 5, 0, 1, 6, 7 }), -- AB+
})

-- blood.dm:408: an incompatible transfusion adds toxin at half the
-- transfused volume. carbon/life.dm:498 says the same for donor blood
-- that reaches the bloodstream as a substance.
local TOXIN_HALF = 0.5

-- BODYTEMP_NORMAL (code/__DEFINES/atmospherics/atmos_mob_interaction.dm:53),
-- the figure the bloodstream holder is declared at; the reaction's
-- toxin lands at body temperature.
local BLOOD_TEMP_K = 310.15

-- Positive 32-bit integer range for donor DNA tokens (1 .. 2^32 - 1),
-- strictly disjoint from `NO_DONOR_DNA = 0` and exact in IEEE-754 f64.
local DNA_SPAN = 0xFFFFFFFF
local KEY_PREFIX = "lunatic/tfs:blood/"
local BODY_KEY_PREFIX = "lunatic/tfs:blood/body/"
local MAX_DISAMBIGUATION = 100000

-- Round-local identity registries (cleared on `round.bootstrap`).
local claimed_keys: { [string]: boolean } = {}
local mind_identities: { DonorIdentity } = {}
local body_identities: { [string]: DonorIdentity } = {}
local donor_by_dna: { [number]: DonorIdentity } = {}
local round_ended = false

local function sanitize_tail(raw: string, max_len: number): string
    local tail = raw:lower():gsub("[^a-z0-9_./-]", "_"):sub(1, max_len)
    if #tail == 0 then
        return "nameless"
    end
    return tail
end

local function claim_unique_key(base: string): string
    if not claimed_keys[base] then
        claimed_keys[base] = true
        return base
    end
    for suffix = 2, MAX_DISAMBIGUATION do
        local candidate = base .. "/" .. tostring(suffix)
        if not claimed_keys[candidate] then
            claimed_keys[candidate] = true
            return candidate
        end
    end
    error("blood_identity: exhausted unique draw keys for " .. base)
end

local function mint_dna(key: string): number
    local drawn = sim.random_keyed("blood_identity.dna", key)
    local candidate = 1 + math.floor(drawn * DNA_SPAN)
    if candidate > DNA_SPAN then
        candidate = DNA_SPAN
    end
    for _ = 1, MAX_DISAMBIGUATION do
        if donor_by_dna[candidate] == nil then
            return candidate
        end
        candidate = if candidate >= DNA_SPAN then 1 else candidate + 1
    end
    error("blood_identity: exhausted unique donor DNA tokens")
end

local function find_mind_identity(mind: Mind): DonorIdentity?
    for _, entry in mind_identities do
        if entry.mind == mind then
            return entry
        end
    end
    return nil
end

local function settled_fields(owner: Handle): (number?, number?)
    local entries = sim.riders(owner)
    if entries == nil then
        return nil, nil
    end
    for _, entry in entries do
        if entry.id == blood_identity.KIND and entry.pending ~= true then
            local fields = entry.fields
            local found_type = fields and fields.type
            local found_dna = fields and fields.dna
            local resolved_type = if typeof(found_type) == "number" then found_type else nil
            local resolved_dna = if typeof(found_dna) == "number" then found_dna else nil
            return resolved_type, resolved_dna
        end
    end
    return nil, nil
end

-- Resolve or assign the round-stable blood identity for `body`.
-- Continuity attaches to the Mind when present (disambiguating crew
-- sharing a name in stamp order so unique names keep their plain key);
-- an unminded body keys on its entity handle string (`mob#<id>@g<gen>`)
-- so matching prototype or body names never collide.
local function resolve_identity(body: Handle): DonorIdentity
    local mind = body.mind
    if mind ~= nil then
        local existing = find_mind_identity(mind)
        if existing ~= nil then
            existing.name = mind.name
            existing.body_ref = body:ref()
            return existing
        end
        local base = KEY_PREFIX .. sanitize_tail(mind.name, 100)
        local key = claim_unique_key(base)
        local drawn = sim.random_keyed("blood_identity.stamp", key)
        local blood_type = blood_identity.pick(drawn)
        local dna = mint_dna(key)
        local created: DonorIdentity = {
            key = key,
            name = mind.name,
            blood_type = blood_type,
            dna = dna,
            mind = mind,
            body_ref = body:ref(),
        }
        mind_identities[#mind_identities + 1] = created
        donor_by_dna[dna] = created
        return created
    end

    local entity_key = tostring(body)
    local existing = body_identities[entity_key]
    if existing ~= nil then
        local current_name = body.name
        if current_name ~= nil and #current_name > 0 then
            existing.name = current_name
        end
        existing.body_ref = body:ref()
        return existing
    end
    local base = BODY_KEY_PREFIX .. sanitize_tail(entity_key, 96)
    local key = claim_unique_key(base)
    local drawn = sim.random_keyed("blood_identity.stamp", key)
    local blood_type = blood_identity.pick(drawn)
    local dna = mint_dna(key)
    local created: DonorIdentity = {
        key = key,
        name = body.name or "nameless",
        blood_type = blood_type,
        dna = dna,
        mind = nil,
        body_ref = body:ref(),
    }
    body_identities[entity_key] = created
    donor_by_dna[dna] = created
    return created
end

blood_identity.settled_fields = settled_fields

-- Clear round-local identity tables at round bootstrap.
function blood_identity.reset(): ()
    table.clear(claimed_keys)
    table.clear(mind_identities)
    table.clear(body_identities)
    table.clear(donor_by_dna)
    round_ended = false
end

function blood_identity.on_round_end(): ()
    round_ended = true
end

-- Display name (`"O-"`, `"A+"`, ...) for a 0-based roster index, or nil.
function blood_identity.name_of(index: number?): string?
    if index == nil then
        return nil
    end
    return blood_identity.NAMES[index + 1]
end

-- True when `donor` blood is safe in a `receiver` body, both 0-based
-- roster indices (blood_types.dm:13, blood.dm:406).
function blood_identity.compatible(receiver: number, donor: number): boolean
    local list = COMPATIBLE[receiver + 1]
    if list == nil then
        return false
    end
    for _, candidate in list do
        if candidate == donor then
            return true
        end
    end
    return false
end

-- Return a caller-owned array in tg's order; never expose COMPATIBLE.
function blood_identity.donors_for(receiver: number): { number }
    local compatible = COMPATIBLE[receiver + 1]
    local donors: { number } = table.create(compatible and #compatible or 0, 0)
    if compatible == nil then
        return donors
    end
    for index, donor in compatible do
        donors[index] = donor
    end
    return donors
end

-- A unit draw through tg's weights, answered as a 0-based roster index.
function blood_identity.pick(u: number): number
    local x = u * TOTAL_WEIGHT
    local acc = 0
    for i, w in WEIGHTS do
        acc += w
        if x < acc then
            return i - 1
        end
    end
    return #WEIGHTS - 1
end

-- The holder's settled blood type, or nil when it holds no typed blood:
-- no rider, or a meeting still waiting on its answer.
function blood_identity.type_of(owner: Handle): number?
    local found_type = settled_fields(owner)
    return found_type
end

-- The holder's settled donor DNA token (`NO_DONOR_DNA = 0` for synthetic
-- packs, positive integer for a donor), or nil when it holds no settled
-- `blood_identity` rider.
function blood_identity.dna_of(owner: Handle): number?
    local _, found_dna = settled_fields(owner)
    return found_dna
end

-- Donor display name registered for `dna`, or nil for synthetic
-- (`NO_DONOR_DNA`) or unknown values.
function blood_identity.donor_name(dna: number?): string?
    if dna == nil or dna == blood_identity.NO_DONOR_DNA then
        return nil
    end
    local entry = donor_by_dna[dna]
    if entry == nil then
        return nil
    end
    if entry.mind ~= nil then
        if not round_ended then
            entry.name = entry.mind.name
        end
        return entry.name
    end
    if entry.body_ref ~= nil then
        local body = sim.resolve(entry.body_ref)
        if body ~= nil and body.alive and body.name ~= nil and #body.name > 0 then
            entry.name = body.name
        end
    end
    return entry.name
end

-- Donor display name for the settled blood in `owner`, or nil when
-- synthetic or untyped.
function blood_identity.donor_of(owner: Handle): string?
    return blood_identity.donor_name(blood_identity.dna_of(owner))
end

-- Assigned donor identity for `body` (readable immediately in the same
-- occurrence before a buffered `sim.rider.set` commits), or nil.
function blood_identity.assigned_for(body: Handle): DonorIdentity?
    local mind = body.mind
    if mind ~= nil then
        return find_mind_identity(mind)
    end
    return body_identities[tostring(body)]
end

-- True only for the exact registered identity currently assigned to `mind`.
function blood_identity.is_current_for(identity: DonorIdentity?, mind: Mind?): boolean
    if identity == nil or mind == nil then
        return false
    end
    return donor_by_dna[identity.dna] == identity and identity.mind == mind
end

-- THE ONE WRITER. Primary call is body.spawn.done after native setup
-- has finalized the Mind and final name; mob.life retries if blood regrows.
-- A supplied read must describe this body in the current synchronous callback.
function blood_identity.stamp(body: Handle, body_state: BodyRead?): DonorIdentity?
    if round_ended then
        return nil
    end
    local existing_type, existing_dna = settled_fields(body)
    if existing_type ~= nil and existing_dna ~= nil then
        local mind = body.mind
        if mind ~= nil then
            local hinted = donor_by_dna[existing_dna]
            if hinted ~= nil and hinted.mind == mind then
                return hinted
            end
            return find_mind_identity(mind)
        end
        return body_identities[tostring(body)]
    end
    local state = if body_state ~= nil then body_state else sim.body.read(body)
    local blood = state and state.fluid or nil
    if blood == nil or blood <= 0 then
        return nil
    end
    local identity = resolve_identity(body)
    local blood_type = if existing_type ~= nil then existing_type else identity.blood_type
    local dna = if existing_dna ~= nil then existing_dna else identity.dna
    sim.rider.set({
        owner = body,
        rider = blood_identity.KIND,
        fields = { type = blood_type, dna = dna },
    })
    return identity
end

-- Caller supplies a blood-bearing vessel, a 0-based index from 0 to 7,
-- and an optional donor DNA token (defaults to `NO_DONOR_DNA` for
-- synthetic blood packs).
function blood_identity.stamp_vessel(vessel: Handle, index: number, dna: number?): ()
    local resolved_dna = if dna ~= nil then dna else blood_identity.NO_DONOR_DNA
    sim.rider.set({
        owner = vessel,
        rider = blood_identity.KIND,
        fields = { type = index, dna = resolved_dna },
    })
end

local function phase_sum(
    entry: MatterPhases,
    phases: { "solid" | "liquid" | "gas" | "suspended" }?
): number
    if phases == nil then
        -- Matches engine `PhaseMask::CONDENSED` default for `sim.matter.transfer`.
        return (entry.liquid or 0) + (entry.solid or 0)
    end
    local sum = 0
    for _, phase in phases do
        if phase == "solid" then
            sum += entry.solid or 0
        elseif phase == "liquid" then
            sum += entry.liquid or 0
        elseif phase == "gas" then
            sum += entry.gas or 0
        elseif phase == "suspended" then
            sum += entry.suspended or 0
        end
    end
    return sum
end

-- Fraction of `source`'s transferable moles that are `blood`, in [0, 1].
function blood_identity.blood_share(
    source: Handle,
    phases: { "solid" | "liquid" | "gas" | "suspended" }?
): number
    local read = sim.matter_read(source)
    if read == nil then
        return 0
    end
    local blood_entry = read.contents.blood
    if blood_entry == nil then
        return 0
    end
    local blood_mol = phase_sum(blood_entry, phases)
    if blood_mol <= 0 then
        return 0
    end
    local total_mol = 0
    for _, entry in read.contents do
        total_mol += phase_sum(entry, phases)
    end
    if total_mol <= 0 then
        return 0
    end
    local share = blood_mol / total_mol
    return if share > 1.0 then 1.0 else share
end

-- Receiver's blood type, falling back to the assigned round identity when
-- an exsanguinated body currently has no settled `blood_identity` rider.
function blood_identity.receiver_type(target: Handle): number?
    local settled = blood_identity.type_of(target)
    if settled ~= nil then
        return settled
    end
    local assigned = blood_identity.assigned_for(target)
    return if assigned ~= nil then assigned.blood_type else nil
end

-- THE ONE MEET DISPATCHER. Receiver wins, settled explicitly: the
-- settled entry's type and donor DNA are written back over the meeting,
-- compatible or not. The meet carries no moles, so an incompatible type
-- settles here and reacts at the transfer completion, which knows the dose.
-- With no settled entry, an assigned body keeps its own identity; otherwise
-- the first pending entry stays (engine docs/matter/rider.md, Meeting).
function blood_identity.on_meet(ev: MatterRiderMeetPayload): ()
    if ev.result ~= "done" then
        return
    end
    local entries = sim.riders(ev.holder)
    if entries == nil then
        return
    end
    local settled_type: number? = nil
    local settled_dna: number? = nil
    local first_type: number? = nil
    local first_dna: number? = nil
    for _, entry in entries do
        if entry.id == blood_identity.KIND then
            local fields = entry.fields
            local found_type = fields and fields.type
            local found_dna = fields and fields.dna
            if typeof(found_type) == "number" and typeof(found_dna) == "number" then
                if first_type == nil then
                    first_type = found_type
                    first_dna = found_dna
                end
                if entry.pending ~= true and settled_type == nil then
                    settled_type = found_type
                    settled_dna = found_dna
                end
            end
        end
    end
    local keep_type = settled_type
    local keep_dna = settled_dna
    if keep_type == nil or keep_dna == nil then
        local body = ev.body
        local assigned = if body ~= nil then blood_identity.assigned_for(body) else nil
        if assigned ~= nil then
            keep_type = assigned.blood_type
            keep_dna = assigned.dna
        else
            keep_type = first_type
            keep_dna = first_dna
        end
    end
    if keep_type == nil or keep_dna == nil then
        return
    end
    sim.rider.set({
        owner = ev.holder,
        rider = blood_identity.KIND,
        fields = { type = keep_type, dna = keep_dna },
    })
end

-- Keep an exsanguinated body's assigned identity if foreign blood arrives
-- while its `blood_identity` rider was cleared by zero blood.
function blood_identity.on_arrived(ev: MatterRiderArrivedPayload): ()
    if ev.result ~= "done" or round_ended then
        return
    end
    local body = ev.body
    if body == nil then
        return
    end
    local assigned = blood_identity.assigned_for(body)
    if assigned == nil then
        return
    end
    local cur_type, cur_dna = settled_fields(ev.holder)
    if cur_type == assigned.blood_type and cur_dna == assigned.dna then
        return
    end
    sim.rider.set({
        owner = ev.holder,
        rider = blood_identity.KIND,
        fields = { type = assigned.blood_type, dna = assigned.dna },
    })
end

-- Plain-value command token for an incompatible transfusion, or nil when
-- either end is untyped, compatible, or carries no blood.
function blood_identity.transfusion_token(
    donor: number?,
    receiver: number?,
    blood_share: number?
): TransfusionToken?
    if donor == nil or receiver == nil then
        return nil
    end
    if blood_identity.compatible(receiver, donor) then
        return nil
    end
    local share = if blood_share ~= nil then blood_share else 1.0
    if share ~= share or share <= 0 then
        return nil
    end
    if share > 1.0 then
        share = 1.0
    end
    return { donor = donor, receiver = receiver, blood_share = share }
end

-- Build a transfusion token directly from source and target handles, scaling
-- incompatible toxin by the source's transferable `blood` mole fraction.
function blood_identity.transfer_token(
    source: Handle,
    target: Handle,
    phases: { "solid" | "liquid" | "gas" | "suspended" }?
): TransfusionToken?
    local donor = blood_identity.type_of(source)
    local receiver = blood_identity.receiver_type(target)
    if donor == nil or receiver == nil or blood_identity.compatible(receiver, donor) then
        return nil
    end
    return blood_identity.transfusion_token(
        donor,
        receiver,
        blood_identity.blood_share(source, phases)
    )
end

-- Answer a transfusion completion (`matter.transfer.done`): an incompatible
-- transfusion that moved blood into a live body answers with tg's toxin at
-- half the moved blood volume (blood.dm:406-410). Riderless or compatible
-- transfers carry no token.
function blood_identity.settle_transfusion(
    target: Handle?,
    moved: number?,
    token: unknown
): ()
    if target == nil or not target.alive or moved == nil or moved <= 0 then
        return
    end
    if type(token) ~= "table" then
        return
    end
    local pair = token :: { [string]: unknown }
    local donor, receiver = pair.donor, pair.receiver
    if type(donor) ~= "number" or type(receiver) ~= "number" then
        return
    end
    if blood_identity.compatible(receiver, donor) then
        return
    end
    local raw_share = pair.blood_share
    local share = if type(raw_share) == "number" then raw_share else 1.0
    if share ~= share or share <= 0 then
        return
    end
    if share > 1.0 then
        share = 1.0
    end
    local toxin_mol = moved * share * TOXIN_HALF
    if toxin_mol <= 0 then
        return
    end
    sim.matter.deposit({
        owner = target,
        substance = "toxin",
        moles = toxin_mol,
        temp_k = BLOOD_TEMP_K,
    })
end

-- Claim the kind's definition and bind its dispatchers. Called once
-- from the blood substance file, the carrier it rides: this roster
-- never runs as a script, so the kind's behavior has to be defined
-- from a file that does.
function blood_identity.attach(): ()
    local definition =
        sim.define("behavior", "lunatic/tfs:" .. blood_identity.KIND, { prototype = blood_identity.KIND })
    definition:handle("matter.rider.meet", { kind = "react" }, blood_identity.on_meet)
    definition:handle("matter.rider.arrived", { kind = "react" }, blood_identity.on_arrived)
end

return blood_identity
