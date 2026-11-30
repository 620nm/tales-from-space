-- Staff step out of their body into an observer and back, as themselves:
-- the same Mind, name and memory ride both (the engine's
-- docs/control/seat.md). Who may is this pack's rule: staff holding
-- Control. Both modes bind it with `observe.install`; the observer plan
-- (`bodies/observer.luau`) answers its own spawn with `observe.on_spawned`.
--
-- Policy: return follows the engine's current character body, even after a
-- transplant. Revocation (docs/STAFF.md) returns or stops the observer.
--
-- A player without Control whose body is dead is offered the same move on
-- the `ghost` panel. The corpse stays their prior; once it lives again the
-- sweep pulls them back into it, so no living player keeps the drift lens.
-- Each trip spends one of the round's body spawns, so trips are capped per
-- player and per round (`GHOST_LIMITS`).
local ui_label = require("@lib/ui_label")

local observe = {}

observe.PLAN = "observer"
local CHANNEL = "observe"
local REALM = "engine.staff"
local RULE = "engine.staff.control"
-- On the Mind until its requested observer is spawned and seated.
observe.LEFT = "lunatic/tfs:observe_left"
-- Mod scope: bodies left behind whose observer has not answered yet, in
-- request order; spawns answer in the order they were asked.
observe.WAITING = "lunatic/tfs:observe_waiting"
-- Mod scope: observers this library spawned; the sweep removes them empty.
observe.TRACKED = "lunatic/tfs:observe_spent"
-- Mod scope: ghost trips, `{ round = n, players = { [key] = { spent, state } } }`;
-- a player's state is "offered" while a dead body may leave, "out" on a trip.
observe.GHOST_TRIPS = "lunatic/tfs:ghost_trips"
-- How many ghost trips one player, and the whole round, may take: the rest
-- of the round's body spawns stay for crew joins.
observe.GHOST_LIMITS = { per_player = 2, per_round = 24 }
local GHOST = "ghost"

-- Which press the document offers: out, back, or none while on the way.
type Offer = "leave" | "return" | "none"

local function may(player: Player): boolean
    return sim.access.account(player, REALM):has(RULE)
end

-- One panel's document: `channel` names both the panel and its label keys.
local function offer_on(channel: string, player: Player, choice: Offer, status: string?, opening: boolean): ()
    local actions: { [string]: number } = {}
    if choice ~= "none" then
        actions[choice] = 0
    end
    local keys = "lunatic/tfs:" .. channel .. "."
    local view: { [string]: any } = {
        title = ui_label.pack(keys .. "title"),
        labels = {
            leave = ui_label.pack(keys .. "leave"),
            ["return"] = ui_label.pack(keys .. "return"),
        },
    }
    if status ~= nil then
        view.note = ui_label.pack(keys .. status)
    end
    -- The view is free JSON, which the command types as an opaque object.
    local json: any = view
    if opening then
        ui.open_participant({ participant = player, channel = channel, view = json, actions = actions })
    else
        ui.update_participant({ participant = player, channel = channel, view = json, actions = actions })
    end
end

local function offer(player: Player, choice: Offer, status: string?, opening: boolean): ()
    offer_on(CHANNEL, player, choice, status, opening)
end

type GhostRow = { spent: number, state: string? }
type GhostTrips = { round: number, players: { [string]: GhostRow } }

local function ghost_trips(): GhostTrips
    return (sim.var("mod", observe.GHOST_TRIPS) :: any) or { round = 0, players = {} }
end

local function ghost_state(player: Player): string?
    local row = ghost_trips().players[player.key]
    return if row ~= nil then row.state else nil
end

-- Set `player`'s ghost state; `spend` counts one trip against both caps.
local function set_ghost(player: Player, state: string?, spend: boolean): ()
    local trips = ghost_trips()
    local row: GhostRow = trips.players[player.key] or { spent = 0, state = nil }
    row.state = state
    if spend then
        row.spent += 1
        trips.round += 1
    end
    trips.players[player.key] = row
    sim.script_var.set({ scope = "mod", key = observe.GHOST_TRIPS, value = trips })
end

-- Whether `player` may still take a ghost trip under both caps.
local function ghost_left(player: Player): boolean
    local trips = ghost_trips()
    local row = trips.players[player.key]
    return trips.round < observe.GHOST_LIMITS.per_round
        and (if row ~= nil then row.spent else 0) < observe.GHOST_LIMITS.per_player
end

local function ghosting(mind: Mind?): boolean
    return mind ~= nil and ghost_state(mind.player) == "out"
end

-- Whether `body` is a running observer this library spawned: its plan
-- says so, and it has not been stopped (`retire`).
local function observing(body: Handle?): boolean
    local read = if body ~= nil then sim.body.read(body) else nil
    return read ~= nil and read.plan == observe.PLAN and read.animate
end

local function waiting(): { any }
    return (sim.var("mod", observe.WAITING) :: { any }?) or {}
end

local function tracked(): { any }
    return (sim.var("mod", observe.TRACKED) :: { any }?) or {}
end

-- What the document offers once a trip is over: the way out to those who
-- may take it, nothing (closed) to those who may not.
local function settle(player: Player, status: string?): ()
    if may(player) then
        offer(player, "leave", status, false)
    else
        ui.close_participant({ participant = player, channel = CHANNEL })
    end
end

-- A live, animate body that is not an observer.
local function steppable(body: Handle): boolean
    local read = sim.body.read(body)
    return read ~= nil and read.animate and read.plan ~= observe.PLAN
end

local function leave(player: Player): ()
    local body = player.body
    local mind = player.mind
    if body == nil or mind == nil or not steppable(body) then
        return
    end
    local ref = body:ref()
    if mind.vars[observe.LEFT] == ref then
        return
    end
    mind.vars[observe.LEFT] = ref
    local queue = waiting()
    table.insert(queue, ref)
    sim.script_var.set({ scope = "mod", key = observe.WAITING, value = queue })
    sim.body.spawn({ plan = observe.PLAN, at = body.tile })
    offer(player, "none", nil, false)
end

-- A player without Control leaves their dead body: one capped trip.
local function ghost_leave(player: Player): ()
    local body = player.body
    local mind = player.mind
    if body == nil or mind == nil or may(player) or ghost_state(player) ~= "offered" then
        return
    end
    local read = sim.body.read(body)
    if read == nil or read.animate or read.plan == observe.PLAN then
        return
    end
    if not ghost_left(player) then
        set_ghost(player, nil, false)
        ui.close_participant({ participant = player, channel = GHOST })
        return
    end
    set_ghost(player, "out", true)
    local ref = body:ref()
    mind.vars[observe.LEFT] = ref
    local queue = waiting()
    table.insert(queue, ref)
    sim.script_var.set({ scope = "mod", key = observe.WAITING, value = queue })
    sim.body.spawn({ plan = observe.PLAN, at = body.tile })
    offer_on(GHOST, player, "none", nil, false)
end

local function come_back(player: Player): ()
    local observer = player.body
    local mind = player.mind
    if observer == nil or mind == nil or not observing(observer) then
        return
    end
    local channel = if ghosting(mind) then GHOST else CHANNEL
    local prior = mind.prior
    local again: Offer = if channel == GHOST then "none" else "return"
    if prior == nil or not sim.control.seat(mind, prior) then
        offer_on(channel, player, again, "stranded", false)
        return
    end
    -- Keep the way back offered until the observer is confirmed empty.
    sim.spawn_task(observer, function()
        sim.sleep(sim.ticks(1 / sim.tick_hz()))
        if observer.mind ~= nil then
            -- Refused when the batch applied: still observing.
            offer_on(channel, mind.player, again, "stranded", false)
            return
        end
        sim.entity.despawn({ entity = observer })
        if channel == GHOST then
            set_ghost(mind.player, nil, false)
            ui.close_participant({ participant = mind.player, channel = GHOST })
        else
            settle(mind.player, nil)
        end
    end)
end

-- The observer plan's spawn answer: seat the Mind that asked first, or
-- remove a body nobody can ride. A spawn whose asker already observes,
-- or whose request was cleared or replaced, is removed unridden.
function observe.on_spawned(ev: EntitySpawnDonePayload): ()
    local queue = waiting()
    local asked = table.remove(queue, 1)
    sim.script_var.set({ scope = "mod", key = observe.WAITING, value = queue })
    local left = if asked ~= nil then sim.resolve(asked) else nil
    local mind = if left ~= nil then left.mind else nil
    local current = mind ~= nil and mind.vars[observe.LEFT] == asked
    local observer = ev.entity
    if current and mind ~= nil and observer ~= nil and ev.outcome == "completed" and sim.control.seat(mind, observer) then
        -- Mind.prior now owns the return target; discard the spawn latch.
        mind.vars[observe.LEFT] = nil
        local list = tracked()
        table.insert(list, observer:ref())
        sim.script_var.set({ scope = "mod", key = observe.TRACKED, value = list })
        if ghosting(mind) then
            offer_on(GHOST, mind.player, "none", "waiting", false)
        else
            offer(mind.player, "return", nil, false)
        end
        return
    end
    if observer ~= nil then
        sim.entity.despawn({ entity = observer })
    end
    if current and mind ~= nil then
        mind.vars[observe.LEFT] = nil
        if ghosting(mind) then
            set_ghost(mind.player, "offered", false)
            offer_on(GHOST, mind.player, "leave", "refused", false)
        else
            settle(mind.player, "refused")
        end
    end
end

-- Opened on every connect: what the player rides decides the offer. A
-- player still choosing a job is offered the way out for when they have
-- a body; pressed before then, it does nothing. An observer whose grant
-- is gone is sent back at once; the way back never needs the grant.
local function on_join(ev: ParticipantJoinDonePayload): ()
    local player = ev.participant
    local body = player.body
    local ghost = ghost_state(player)
    if ghost == "out" and observing(body) then
        offer_on(GHOST, player, "none", "waiting", true)
        return
    elseif ghost == "offered" then
        -- Re-read the body: the sweep may not have seen a revival yet.
        local read = if body ~= nil then sim.body.read(body) else nil
        if read ~= nil and not read.animate and read.plan ~= observe.PLAN then
            offer_on(GHOST, player, "leave", nil, true)
        else
            set_ghost(player, nil, false)
        end
        return
    end
    if observing(body) then
        offer(player, "return", nil, true)
        if not may(player) then
            come_back(player)
        end
        return
    end
    if not may(player) then
        return
    end
    local mind = player.mind
    local pending = body ~= nil and mind ~= nil and mind.vars[observe.LEFT] == body:ref()
    local choice: Offer = if pending then "none" else "leave"
    offer(player, choice, nil, true)
end

-- Any press without the grant is a press of the way back.
local function on_action(ev: UiActionPayload): ()
    if ev.channel == GHOST then
        if ev.action == "leave" then
            ghost_leave(ev.participant)
        end
        return
    end
    if ev.channel ~= CHANNEL then
        return
    end
    local player = ev.participant
    if ev.action == "return" or not may(player) then
        come_back(player)
    elseif ev.action == "leave" then
        leave(player)
    end
end

-- A revoked observer with no living body to go back to is stopped: the
-- observer becomes a dead body, so its rider is any dead player of the
-- mode (its lens, its respawn offer), with no panel left to act on.
local function retire(player: Player, observer: Handle): ()
    sim.set_body_facts(observer, {
        lens = "retired",
        animate = false,
        controllable = false,
        label = "Dead",
    })
    ui.close_participant({ participant = player, channel = CHANNEL })
end

-- Remove observers this library spawned once nobody rides them.
local function clear_unridden(list: { any }): ()
    if #list == 0 then
        return
    end
    local kept = {}
    for _, ref in list do
        local observer = sim.resolve(ref)
        if observer ~= nil and observer.mind == nil then
            sim.entity.despawn({ entity = observer })
        elseif observer ~= nil then
            table.insert(kept, ref)
        end
    end
    if #kept ~= #list then
        sim.script_var.set({ scope = "mod", key = observe.TRACKED, value = kept })
    end
end

-- Offer the ghost panel to a player without Control whose body lies dead,
-- while trips remain; withdraw it once the trip or the dead body is over.
local function offer_ghost(player: Player, mind: Mind): ()
    local state = ghost_state(player)
    if may(player) or mind.vars[observe.LEFT] ~= nil then
        return
    end
    local read = if player.body ~= nil then sim.body.read(player.body) else nil
    local observer = read ~= nil and read.plan == observe.PLAN
    local dead = read ~= nil and not read.animate and not observer
    local over = (state == "out" and not observer) or (state == "offered" and not dead)
    if over then
        set_ghost(player, nil, false)
        ui.close_participant({ participant = player, channel = GHOST })
    elseif state == nil and dead and ghost_left(player) then
        set_ghost(player, "offered", false)
        offer_on(GHOST, player, "leave", nil, true)
    end
end

-- Seconds between observer cleanup passes.
local SWEEP_SECONDS = 2

-- A mode's `clock.second`: unauthorized riders go home or stop; empty
-- observers this library spawned are removed.
function observe.on_second(ev: ClockSecondPayload): ()
    if math.floor(ev.elapsed_seconds) % SWEEP_SECONDS ~= 0 then
        return
    end
    -- Past `round.end` the round's vars are closed and its seconds still
    -- tick: the first read says so, and there is nothing left to sweep.
    local open, list = pcall(tracked)
    if not open then
        return
    end
    for _, mind in sim.query.minds({ current = true }) do
        local player = mind.player
        offer_ghost(player, mind)
        -- A ghost whose body lives again goes back to it, never drifts on.
        local revived = mind.prior
        if ghosting(mind) and observing(player.body) and revived ~= nil and steppable(revived) then
            come_back(player)
        end
        if observing(player.body) and not may(player) and not ghosting(mind) then
            local prior = mind.prior
            if prior ~= nil and steppable(prior) then
                come_back(player)
            else
                retire(player, assert(player.body))
            end
        end
    end
    clear_unridden(list)
end

function observe.install(behavior: Definition): ()
    behavior:handle("participant.join.done", { kind = "react" }, on_join)
    behavior:handle("ui.action", { kind = "react" }, on_action)
end

return observe
