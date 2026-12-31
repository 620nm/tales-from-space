-- THE WOUND, written once: what a damaging blow does to a body that
-- has blood in it. `main.luau` subscribes `on_wound` to the damage
-- receipt; everything below is the one answer every weapon shares.
--
-- Three gates, in order. The receipt must have applied something; the
-- applied pools must include brute — burns, toxins and oxygen loss do
-- not open a bleeder; and the victim must HAVE blood, which is the
-- `blood` field's presence rather than any plan id (a plan with no
-- `blood` block has none, and the engine says so by absence).
--
-- What a wound then does, in order: bleed stacks on the worst-hurt
-- part while the victim is still alive on the receipt, the
-- flesh-impact sound on the victim's tile, the spilled blood as
-- matter on that tile, and the splatter mark over it, aimed along
-- the spray. One instance per (tile, decal), so repeated hits
-- repaint rather than stack. Deck blood forensics lives in a pack
-- table keyed by that decal instance, written from the victim here
-- rather than read off vessel rider `dna`.
--
-- The receipt names no ZONE and no ATTACKER — target, pools and
-- outcome only — so both are derived. The zone is the part carrying
-- the most brute, ties broken toward the alphabetically first zone so
-- the choice is stable whatever order the rows arrive in. Direction
-- is correlated, not carried: `lib/blast.luau` notes each epicenter
-- at detonation, and a wound landing within a tick of one aims its mark
-- along the away sign. Past the window — pellets fly for ticks — a wound leaves
-- an aimed mark's side alone, and only a bare tile gets the un-aimed
-- north. The mark stays on the victim's tile either way.
--
-- The knobs are module locals (the `blast.luau` precedent), not
-- `content/tuning.luau`: that file is the engine's native-knob schema
-- and no script can read it, so blood numbers there would be dead
-- text that looks live.
local blood_identity = require("@lib/blood_identity")
local research_awards = require("@lib/research/awards")

local bloodshed = {}

bloodshed.FORENSICS_TIMER = "lunatic/tfs:bloodshed_forensics"
local FORENSICS_LEDGER_KIND = "lunatic/tfs:deck_blood_forensics"

export type DeckBloodForensics = {
    instance: number,
    victim: string,
    dna: number?,
    blood_type: number?,
}

type PendingForensics = {
    at: TileAddress,
    prior_instance: number?,
    queued_tick: number,
    victim: string,
    dna: number?,
    blood_type: number?,
}

-- Recent blast epicenters, oldest first, each `{ tick, at }`. A
-- wound within the window of the newest sprays away from it; the
-- bound is memory hygiene, the window the correlation.
local EPICENTER_WINDOW_TICKS = 1
local EPICENTER_KEEP = 8
local epicenters: { { tick: number, at: TileAddress } } = {}
local suppressed: { [string]: number } = {}
local deck_forensics: { [number]: DeckBloodForensics } = {}
local pending_forensics: { PendingForensics } = {}
local forensics_timer_armed = false

function bloodshed.reset(): ()
    table.clear(epicenters)
    table.clear(suppressed)
    table.clear(deck_forensics)
    table.clear(pending_forensics)
    forensics_timer_armed = false
end

-- Suppress combat wound bleed/splatter for `target` on this tick (e.g.
-- surgical bone/organ cuts whose bleeding is owned by `part_flag_leaks`).
function bloodshed.suppress_for(target: Handle): ()
    suppressed[tostring(target)] = sim.tick()
end

-- Note where a blast went off. `blast.apply` and `blast.cast` both
-- call this on the same tick and tile; repeats on a noted tick and tile
-- are no-ops.
function bloodshed.note_blast(at: TileAddress): ()
    local tick = sim.tick()
    local last = epicenters[#epicenters]
    if last ~= nil and last.tick == tick and last.at.instance == at.instance and last.at.x == at.x and last.at.y == at.y then
        return
    end
    epicenters[#epicenters + 1] = { tick = tick, at = at }
    while #epicenters > EPICENTER_KEEP do
        table.remove(epicenters, 1)
    end
end

local function sign(n: number): number
    if n > 0 then
        return 1
    elseif n < 0 then
        return -1
    else
        return 0
    end
end

local function blood_decal_at(at: TileAddress): DecalInfo?
    local newest: DecalInfo? = nil
    for _, decal in sim.decals_at(at) do
        if decal.decal == "spill" then
            if newest == nil or decal.instance > newest.instance then
                newest = decal
            end
        end
    end
    return newest
end

local function victim_name(target: Handle): string
    local mind = target.mind
    if mind ~= nil and type(mind.name) == "string" and mind.name ~= "" then
        return mind.name
    end
    if type(target.name) == "string" and target.name ~= "" then
        return target.name
    end
    return "unknown"
end

local function record_forensics(
    instance: number,
    at: TileAddress,
    victim: string,
    dna: number?,
    blood_type: number?,
    retired: number?
): ()
    if retired ~= nil and retired ~= instance then
        deck_forensics[retired] = nil
    end
    local prior = deck_forensics[instance]
    if
        prior ~= nil
        and prior.victim == victim
        and prior.dna == dna
        and prior.blood_type == blood_type
    then
        return
    end
    deck_forensics[instance] = {
        instance = instance,
        victim = victim,
        dna = dna,
        blood_type = blood_type,
    }
    sim.ledger.record({
        kind = FORENSICS_LEDGER_KIND,
        fields = {
            instance = instance,
            victim = victim,
            dna = dna,
            blood_type = blood_identity.name_of(blood_type),
        },
    })
    local target_key = if dna ~= nil then "dna:" .. tostring(dna) else "victim:" .. victim
    research_awards.grant("sec_blood_forensics", {
        site = at,
        target_key = target_key,
    })
end

local function find_pending(at: TileAddress): PendingForensics?
    for _, entry in pending_forensics do
        if entry.at == at then
            return entry
        end
    end
    return nil
end

local function schedule_forensics_flush(): ()
    if forensics_timer_armed then
        return
    end
    local refusal = sim.timer.schedule({
        id = bloodshed.FORENSICS_TIMER,
        scope = "round",
        delay_seconds = sim.seconds(1),
    })
    if refusal == nil then
        forensics_timer_armed = true
    end
end

local function queue_forensics(
    at: TileAddress,
    prior_instance: number?,
    victim: string,
    dna: number?,
    blood_type: number?
): ()
    local now = sim.tick()
    local existing = find_pending(at)
    if existing ~= nil then
        existing.queued_tick = now
        existing.victim = victim
        existing.dna = dna
        existing.blood_type = blood_type
    else
        pending_forensics[#pending_forensics + 1] = {
            at = at,
            prior_instance = prior_instance,
            queued_tick = now,
            victim = victim,
            dna = dna,
            blood_type = blood_type,
        }
    end
    schedule_forensics_flush()
end

-- Commit queued forensics for blood decals whose `sim.decal.place`
-- already landed on an earlier tick.
function bloodshed.flush_pending(): ()
    if #pending_forensics == 0 then
        return
    end
    local now = sim.tick()
    local batch = pending_forensics
    pending_forensics = {}
    for _, pending in batch do
        if pending.queued_tick >= now then
            pending_forensics[#pending_forensics + 1] = pending
        elseif pending.at.instance.alive then
            local decal = blood_decal_at(pending.at)
            if decal ~= nil then
                record_forensics(
                    decal.instance,
                    pending.at,
                    pending.victim,
                    pending.dna,
                    pending.blood_type,
                    pending.prior_instance
                )
            end
        end
    end
    if #pending_forensics > 0 then
        schedule_forensics_flush()
    end
end

-- A mark still waiting for its decal goes along with the floor it is on.
function bloodshed.carry(moved: (at: TileAddress) -> TileAddress?): ()
    for _, pending in pending_forensics do
        pending.at = moved(pending.at) or pending.at
    end
end

function bloodshed.on_forensics_timer(_ev: TimerFirePayload): ()
    forensics_timer_armed = false
    bloodshed.flush_pending()
end

function bloodshed.forensics_of(instance: number): DeckBloodForensics?
    bloodshed.flush_pending()
    return deck_forensics[instance]
end

function bloodshed.forensics_at(at: TileAddress): DeckBloodForensics?
    bloodshed.flush_pending()
    local decal = blood_decal_at(at)
    if decal == nil then
        return nil
    end
    return deck_forensics[decal.instance]
end

function bloodshed.clear_forensics(instance: number): ()
    deck_forensics[instance] = nil
end

-- Which way this victim's mark aims: the away sign off the newest
-- recent epicenter as a cardinal word, or nil when no blast is
-- recent or the victim stands on it. A diagonal resolves east-west:
-- the words name one cardinal bit. Ticks only move forward, so the
-- first stale entry ends the scan.
local function spray_facing(victim_at: TileAddress): string?
    local now = sim.tick()
    for i = #epicenters, 1, -1 do
        local e = epicenters[i]
        if now - e.tick > EPICENTER_WINDOW_TICKS then
            break
        end
        if e.at.instance ~= victim_at.instance then
            continue
        end
        local dx = sign(victim_at.x - e.at.x)
        if dx > 0 then
            return "e"
        elseif dx < 0 then
            return "w"
        end
        local dy = sign(victim_at.y - e.at.y)
        if dy > 0 then
            return "s"
        elseif dy < 0 then
            return "n"
        end
        return nil
    end
    return nil
end

-- One stack per point of brute: a stack is one 2 s pass of bleeding
-- at 0.5 units/s, so a toolbox hit (10) costs 10 units over 20 s on
-- top of what the tile takes below. The engine clamps a part at 40.
local BRUTE_PER_STACK = 1.0
-- A tenth of a unit per point of brute: a toolbox hit spills 1 unit
-- (10 mL), one visible splash and its mark. tg spills splatter
-- decals liberally per hit; the pool is this engine's own matter.
local SPLATTER_UNITS_PER_BRUTE = 0.1
-- 1 tg-u := 0.025 mol (the engine's docs/chemistry/tg-bridge.md).
local U = 0.025
-- Blood leaves the body at body temperature: BODYTEMP_NORMAL
-- (code/__DEFINES/atmospherics/atmos_mob_interaction.dm:53), the same
-- figure the bloodstream holder is declared at.
local SPILL_TEMP_K = 310.15

-- Where the blow opened skin: the part carrying the most brute, or
-- nil when no part shows any. Deterministic under any row order.
local function wound_zone(target: Handle): string?
    local parts = sim.parts(target)
    if parts == nil then
        return nil
    end
    local best = ""
    local worst = -1
    for zone, row in parts do
        local brute = row.pools.brute
        if type(zone) == "string" and type(brute) == "number" and brute > 0 then
            if brute > worst or (brute == worst and zone < best) then
                best = zone
                worst = brute
            end
        end
    end
    if worst < 0 then
        return nil
    end
    return best
end

-- Blood out of `target` onto `at`: the matter, the mark over it, and whose it
-- was. The mark's forensics may arm a round timer.
function bloodshed.spill(target: Handle, at: TileAddress, moles: number): ()
    sim.matter.deposit({
        owner = at.matter,
        substance = "blood",
        moles = moles,
        temp_k = SPILL_TEMP_K,
    })
    local victim = victim_name(target)
    local assigned = blood_identity.assigned_for(target)
    local blood_type, dna = blood_identity.settled_fields(target)
    if assigned ~= nil then
        if blood_type == nil then
            blood_type = assigned.blood_type
        end
        if dna == nil then
            dna = assigned.dna
        end
    end
    local facing = spray_facing(at)
    local existing = blood_decal_at(at)
    if facing == nil and existing ~= nil then
        -- Uncorrelated: an aimed mark keeps its side. The engine
        -- defaults an un-aimed placement to north, so repainting here
        -- would turn a blast's spray into a brawl's — but a tile with
        -- no blood mark yet still gets its un-aimed one.
        local pending = find_pending(at)
        if pending ~= nil then
            pending.victim = victim
            pending.dna = dna
            pending.blood_type = blood_type
            return
        end
        record_forensics(existing.instance, at, victim, dna, blood_type, nil)
        return
    end
    if existing ~= nil and facing ~= nil and existing.facing ~= facing then
        sim.decal.remove({ at = at, instance = existing.instance })
    end
    sim.decal.place({ at = at, decal = "spill", color = "blood", facing = facing })
    queue_forensics(
        at,
        if existing ~= nil then existing.instance else nil,
        victim,
        dna,
        blood_type
    )
end

-- The whole wound: bleed, thump, pool, mark, and deck forensics.
-- `brute` is the applied brute pool off the receipt, already gated
-- positive by the caller. `audible` is whether a live actor stands
-- behind the receipt, and `animate` whether the victim is still alive
-- on it. The thump and the pool ERROR with no live actor to scope to
-- (`sim.sound.play`, `sim.matter.deposit`), so an actorless wound
-- returns before them; the mark, which would admit without one, goes
-- with them, and the wound leaves no trace. The bleed itself needs a
-- living body: the dead don't bleed (tests/bodies/bloodshed_test.luau).
function bloodshed.shed(target: Handle, brute: number, audible: boolean, animate: boolean): ()
    local zone = wound_zone(target)
    if animate and zone ~= nil then
        local stacks = math.max(1, math.floor(brute / BRUTE_PER_STACK + 0.5))
        sim.body.leak({ entity = target, zone = zone, reservoir = "blood", stacks = stacks })
    end
    if not audible then
        return
    end
    local at = target.tile
    if at == nil then
        return
    end
    sim.sound.play({ sound = "punch", at = at, seen_subject = target })
    bloodshed.splatter(target, at, brute)
end

-- The pool and mark a blow of this much brute leaves on `at`.
function bloodshed.splatter(target: Handle, at: TileAddress, brute: number): ()
    bloodshed.spill(target, at, brute * SPLATTER_UNITS_PER_BRUTE * U)
end

-- The receipt subscriber. `applied` is the whole-body pool map the
-- resolution landed; anything but `done` is a receipt about a blow
-- that never happened.
function bloodshed.on_wound(ev: DamageResolvedDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    local brute = ev.applied.brute or 0
    if brute <= 0 then
        return
    end
    local key = tostring(ev.target)
    if suppressed[key] == sim.tick() then
        return
    end
    suppressed[key] = nil
    local body = sim.body.read(ev.target)
    if body == nil or body.fluid == nil then
        return
    end
    bloodshed.shed(ev.target, brute, ev.actor_mind ~= nil, body.animate)
end

return bloodshed
