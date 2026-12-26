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
-- The pack caps dead-body ghost trips per player and per round (`GHOST_LIMITS`).
local ui_label = require("@lib/ui_label")
local living_observe = require("@lib/observation/living")

local observe = {}

observe.PLAN = "observer"
local CHANNEL = "observe"
local REALM = "engine.staff"
local RULE = "engine.staff.control"
-- Static tag on observer body prototypes (`bodies/observer.luau`, `bodies/room_observer.luau`).
observe.BODY_TAG = "lunatic/tfs:observer_body"
-- Dynamic tag added once an observer is seated; swept to despawn empty observers.
observe.TRACKED_TAG = "lunatic/tfs:tracked_observer"
observe.CLEANUP_SWEEP = "lunatic/tfs:observer_cleanup"
-- Round-scoped policy timer (ghost offers, living observation, revocation) and
-- entity-scoped 1-tick confirmation timer after a return seat request.
observe.POLICY_TIMER = "lunatic/tfs:observe_policy"
observe.RETURN_TIMER = "lunatic/tfs:observe_return_confirm"
-- Seconds between observer policy and empty-observer cleanup passes.
observe.SWEEP_SECONDS = 2
-- Pack-authored per-player and per-round limits for dead-body ghost trips.
observe.GHOST_LIMITS = { per_player = 2, per_round = 24 }
local GHOST = "ghost"
local wide_positions: { TileAddress } = {}
local round_ended = false

-- Which press the document offers: out, back, or none while on the way.
type Offer = "leave" | "return" | "none"

type PendingReturn = {
    mind: Mind,
    channel: string,
    again: Offer,
}
type LeftBody = { mind: Mind, ref: EntityRef }
type GhostRow = { spent: number, state: string? }
type GhostTrips = { round: number, players: { [string]: GhostRow } }

local pending_returns: { [string]: PendingReturn } = {}
local left_bodies: { LeftBody } = {}
local waiting_queue: { EntityRef } = {}
local trips_state: GhostTrips = { round = 0, players = {} }
-- Who has lost a body and has no new one, by player key: `afterlife.luau` has
-- the word there, and neither panel here is offered.
local bodiless: { [string]: boolean } = {}

local function get_left(mind: Mind): EntityRef?
    for _, entry in left_bodies do
        if entry.mind == mind then
            return entry.ref
        end
    end
    return nil
end

local function set_left(mind: Mind, ref: EntityRef?): ()
    for index, entry in left_bodies do
        if entry.mind == mind then
            if ref == nil then
                table.remove(left_bodies, index)
            else
                entry.ref = ref
            end
            return
        end
    end
    if ref ~= nil then
        left_bodies[#left_bodies + 1] = { mind = mind, ref = ref }
    end
end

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
        ui.open_participant({
            participant = player,
            channel = channel,
            title = sim.msg(keys .. "title", {}),
            view = json,
            actions = actions,
        })
    else
        ui.update_participant({ participant = player, channel = channel, view = json, actions = actions })
    end
end

local function offer(player: Player, choice: Offer, status: string?, opening: boolean): ()
    offer_on(CHANNEL, player, choice, status, opening)
end

local function ghost_offer(player: Player, choice: Offer, status: string?, opening: boolean): ()
    offer_on(GHOST, player, choice, status, opening)
end

local function living_join(player: Player, is_staff: boolean): boolean
    local body, mind = player.body, player.mind
    if body == nil or mind == nil then
        return false
    end
    local read = sim.body.read(body)
    if read ~= nil and read.plan == living_observe.PLAN then
        if not read.animate or living_observe.retire_if_prior_lost(mind, body) then
            living_observe.clear_trip(mind)
            return true
        end
        local prior = assert(mind.prior)
        local trip = living_observe.read_trip(mind)
        local phase = if trip ~= nil and trip.phase == "returning" then "returning" else "active"
        living_observe.write_trip(
            mind,
            phase,
            prior:ref(),
            if trip ~= nil and trip.phase ~= "offered" then trip.id else nil
        )
        if read.controllable then
            sim.body.set_facts({ entity = body, facts = { controllable = false } })
        end
        if phase == "returning" then
            ghost_offer(player, "none", "living_waiting", true)
        else
            ghost_offer(player, "return", nil, true)
        end
        return true
    end
    local trip = living_observe.read_trip(mind)
    if trip ~= nil and trip.phase == "pending" and sim.resolve(trip.body) == body
        and living_observe.rides(mind, body)
    then
        if is_staff then
            living_observe.clear_trip(mind)
            ui.close_participant({ participant = player, channel = GHOST })
            return false
        end
        ghost_offer(player, "none", "living_waiting", true)
        return true
    end
    if trip ~= nil then
        living_observe.clear_trip(mind)
    end
    if is_staff or not living_observe.live(read) then
        return false
    end
    living_observe.offer_live(mind, body, ghost_offer, true, nil)
    return true
end

local function living_action(player: Player, action: string, is_staff: boolean): boolean
    local body, mind = player.body, player.mind
    if body == nil or mind == nil then
        return false
    end
    local read = sim.body.read(body)
    if read ~= nil and read.plan == living_observe.PLAN then
        if action == "return" and read.animate then
            if not living_observe.retire_if_prior_lost(mind, body) then
                living_observe.return_to_prior(mind, body, ghost_offer)
            end
        end
        return true
    end
    local trip = living_observe.read_trip(mind)
    if trip ~= nil and trip.phase == "pending" then
        ghost_offer(player, "none", "living_waiting", false)
        return true
    end
    if action ~= "leave" or is_staff or not living_observe.live(read) or not living_observe.rides(mind, body) then
        return false
    end
    if trip == nil or trip.phase ~= "offered" or trip.body ~= body:ref() then
        living_observe.offer_live(mind, body, ghost_offer, false, trip)
        return true
    end
    local at = living_observe.direct_tile(body)
    if at == nil then
        ghost_offer(player, "leave", "refused", false)
        return true
    end
    local request = { id = trip.id, body = body:ref(), at = at }
    living_observe.write_trip(mind, "pending", request.body, request.id)
    living_observe.requests[#living_observe.requests + 1] = request
    sim.body.spawn({ plan = living_observe.PLAN, at = at })
    ghost_offer(player, "none", "living_waiting", false)
    return true
end

local function ghost_state(player: Player): string?
    local row = trips_state.players[player.key]
    return if row ~= nil then row.state else nil
end

-- Set `player`'s ghost state; `spend` counts one trip against both caps.
local function set_ghost(player: Player, state: string?, spend: boolean): ()
    local row: GhostRow = trips_state.players[player.key] or { spent = 0, state = nil }
    row.state = state
    if spend then
        row.spent += 1
        trips_state.round += 1
    end
    trips_state.players[player.key] = row
end

-- Whether `player` may still take a ghost trip under both caps.
local function ghost_left(player: Player): boolean
    local row = trips_state.players[player.key]
    return trips_state.round < observe.GHOST_LIMITS.per_round
        and (if row ~= nil then row.spent else 0) < observe.GHOST_LIMITS.per_player
end

-- Whether somebody whose body is gone may still look round.
function observe.may_look_on(player: Player): boolean
    return may(player) or ghost_left(player)
end

-- The body is gone, and with it every way out of it or back.
function observe.body_lost(player: Player, mind: Mind): ()
    bodiless[player.key] = true
    set_left(mind, nil)
    living_observe.clear_trip(mind)
    set_ghost(player, nil, false)
    ui.close_participant({ participant = player, channel = GHOST })
    ui.close_participant({ participant = player, channel = CHANNEL })
end

-- `player` rides `observer` now and has no body to go back to.
function observe.look_on(player: Player, observer: Handle): ()
    sim.tag.add({ entity = observer, tag = observe.TRACKED_TAG })
    set_ghost(player, "out", not may(player))
end

function observe.body_found(player: Player): ()
    bodiless[player.key] = nil
    if may(player) then
        offer(player, "leave", nil, true)
    end
end

local function ghosting(mind: Mind?): boolean
    local player = if mind ~= nil then mind.player else nil
    return player ~= nil and ghost_state(player) == "out"
end

-- A running observer plan is active only while its body animates.
local function wide_observer(read: BodyRead?): boolean
    return read ~= nil and read.plan == observe.PLAN and read.animate
end

-- Whether `body` is a running observer this library spawned.
local function observing(body: Handle?): boolean
    local read = if body ~= nil then sim.body.read(body) else nil
    return wide_observer(read)
end

local function current_observing(player: Player, body: Handle?, read: BodyRead?): boolean
    local current_body = player.body
    if current_body == body then
        return wide_observer(read)
    end
    return observing(current_body)
end

local function same_tile(body: Handle, expected: TileAddress): boolean
    local actual = living_observe.direct_tile(body)
    return actual ~= nil and actual == expected
end

local function spawn_wide(body: Handle, at: TileAddress): ()
    if #waiting_queue == 0 then
        table.clear(wide_positions)
    end
    waiting_queue[#waiting_queue + 1] = body:ref()
    wide_positions[#wide_positions + 1] = at
    sim.body.spawn({ plan = observe.PLAN, at = at })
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
    local at = living_observe.direct_tile(body)
    if at == nil then
        settle(player, "refused")
        return
    end
    local ref = body:ref()
    if get_left(mind) == ref then
        return
    end
    set_left(mind, ref)
    spawn_wide(body, at)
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
    local at = living_observe.direct_tile(body)
    if at == nil then
        offer_on(GHOST, player, "leave", "refused", false)
        return
    end
    if not ghost_left(player) then
        set_ghost(player, nil, false)
        ui.close_participant({ participant = player, channel = GHOST })
        return
    end
    set_ghost(player, "out", true)
    local ref = body:ref()
    set_left(mind, ref)
    spawn_wide(body, at)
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
    if prior == nil or not sim.control.seat({ mind = mind, entity = prior }) then
        offer_on(channel, player, again, "stranded", false)
        return
    end
    -- Keep the way back offered until the observer is confirmed empty.
    pending_returns[tostring(observer)] = {
        mind = mind,
        channel = channel,
        again = again,
    }
    sim.timer.schedule({
        id = observe.RETURN_TIMER,
        scope = observer,
        delay_seconds = sim.seconds(1),
    })
end

-- The observer plan's spawn answer: seat the Mind that asked first, or
-- remove a body nobody can ride. A spawn whose asker already observes,
-- or whose request was cleared or replaced, is removed unridden.
function observe.on_spawned(ev: EntitySpawnDonePayload): ()
    local asked = table.remove(waiting_queue, 1)
    local expected = table.remove(wide_positions, 1)
    local left = if asked ~= nil then sim.resolve(asked) else nil
    local mind = if left ~= nil then left.mind else nil
    local observer = ev.entity
    local player = if mind ~= nil then mind.player else nil
    local ghost = mind ~= nil and ghosting(mind)
    local pending = asked ~= nil and mind ~= nil and get_left(mind) == asked
    local current = pending
        and left ~= nil
        and mind ~= nil
        and player ~= nil
        and left.mind == mind
        and player.mind == mind
        and player.body == left
    local source_read = if left ~= nil then sim.body.read(left) else nil
    local observer_read = if observer ~= nil then sim.body.read(observer) else nil
    local source_ready = if ghost then source_read ~= nil and not source_read.animate else left ~= nil and steppable(left)
    local policy_current = player ~= nil and (if ghost then not may(player) else may(player))
    local placed = expected ~= nil
        and left ~= nil
        and same_tile(left, expected)
        and observer ~= nil
        and same_tile(observer, expected)
    if current
        and player ~= nil
        and policy_current
        and source_ready
        and placed
        and observer ~= nil
        and observer.mind == nil
        and observer_read ~= nil
        and observer_read.plan == observe.PLAN
        and ev.result == "done"
        and mind ~= nil
        and player ~= nil
        and sim.control.seat({ mind = mind, entity = observer })
    then
        -- Mind.prior now owns the return target; discard the spawn latch.
        set_left(mind, nil)
        sim.tag.add({ entity = observer, tag = observe.TRACKED_TAG })
        if ghost then
            offer_on(GHOST, player, "none", "waiting", false)
        else
            offer(player, "return", nil, false)
        end
        return
    end
    if observer ~= nil and observer.mind == nil then
        sim.entity.despawn({ entity = observer })
    end
    if pending and mind ~= nil and get_left(mind) == asked then
        set_left(mind, nil)
        if ghost and player ~= nil and may(player) then
            set_ghost(player, nil, false)
            ui.close_participant({ participant = player, channel = GHOST })
        elseif ghost and player ~= nil then
            set_ghost(player, "offered", false)
            offer_on(GHOST, player, "leave", "refused", false)
        else
            local current_player = if mind ~= nil then mind.player else nil
            if current_player ~= nil then
                settle(current_player, "refused")
            end
        end
    end
end

function observe.on_living_spawned(ev: EntitySpawnDonePayload): ()
    living_observe.on_spawned(ev, may, ghost_offer)
end

-- Opened on every connect: what the player rides decides the offer. A
-- player still choosing a job is offered the way out for when they have
-- a body; pressed before then, it does nothing. An observer whose grant
-- is gone is sent back at once; the way back never needs the grant.
local function on_join(ev: ParticipantJoinDonePayload): ()
    local player = ev.participant
    if bodiless[player.key] then
        return
    end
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
    if not observing(body) and living_join(player, may(player)) then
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
    local pending = body ~= nil and mind ~= nil and get_left(mind) == body:ref()
    local choice: Offer = if pending then "none" else "leave"
    offer(player, choice, nil, true)
end

-- Any press without the grant is a press of the way back.
local function on_action(ev: UiActionPayload): ()
    if ev.channel == GHOST then
        if living_action(ev.participant, ev.action, may(ev.participant)) then
            return
        end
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
    sim.body.set_facts({
        entity = observer,
        facts = {
            lens = "retired",
            animate = false,
            controllable = false,
            label = "Dead",
        },
    })
    ui.close_participant({ participant = player, channel = CHANNEL })
end

-- Offer the ghost panel to a player without Control whose body lies dead,
-- while trips remain; withdraw it once the trip or the dead body is over.
local function offer_ghost(player: Player, mind: Mind, is_staff: boolean, read: BodyRead?): ()
    local state = ghost_state(player)
    if is_staff or get_left(mind) ~= nil then
        return
    end
    local retired_living = read ~= nil and read.plan == living_observe.PLAN and not read.animate
    local observer = read ~= nil and read.plan == observe.PLAN
    local dead = read ~= nil and not read.animate and not observer
    local over = retired_living or (state == "out" and not observer) or (state == "offered" and not dead)
    if over then
        set_ghost(player, nil, false)
        if player.mind == mind then
            ui.close_participant({ participant = player, channel = GHOST })
        end
    elseif state == nil and dead and ghost_left(player) then
        set_ghost(player, "offered", false)
        if player.mind == mind then
            offer_on(GHOST, player, "leave", nil, true)
        end
    end
end

local function living_second(
    hint: number,
    mind: Mind,
    player: Player,
    body: Handle?,
    read: BodyRead?,
    is_staff: boolean
): number
    if wide_observer(read) then
        return hint
    end
    if body == nil then
        living_observe.clear_trip(mind)
        return hint
    end
    if read ~= nil and read.plan == living_observe.PLAN then
        if not read.animate or living_observe.retire_if_prior_lost(mind, body) then
            living_observe.clear_trip(mind)
            return hint
        end
        local prior = assert(mind.prior)
        local trip, following = living_observe.read_trip(mind, hint)
        if trip == nil or trip.body ~= prior:ref()
            or (trip.phase ~= "active" and trip.phase ~= "returning")
        then
            living_observe.write_trip(mind, "active", prior:ref(), if trip ~= nil then trip.id else nil)
            ghost_offer(player, "return", nil, true)
        end
        if read.controllable then
            sim.body.set_facts({ entity = body, facts = { controllable = false } })
        end
        return following
    end
    local trip, following = living_observe.read_trip(mind, hint)
    if trip ~= nil and trip.phase == "pending" and sim.resolve(trip.body) == body
        and living_observe.rides(mind, body)
    then
        if is_staff then
            living_observe.clear_trip(mind)
            ui.close_participant({ participant = player, channel = GHOST })
        end
        return if is_staff then hint else following
    end
    if is_staff or not living_observe.live(read) then
        if trip ~= nil then
            living_observe.clear_trip(mind)
            if ghost_state(player) == nil then
                ui.close_participant({ participant = player, channel = GHOST })
            end
        end
        return hint
    end
    if trip == nil or trip.phase ~= "offered" or trip.body ~= body:ref() then
        living_observe.offer_live(mind, body, ghost_offer, true, trip)
    end
    return following
end

-- Paged sweep of seated observers: remove any observer once nobody rides it.
function observe.on_observer_sweep(ev: SweepPagePayload): ()
    if ev.sweep ~= observe.CLEANUP_SWEEP or round_ended then
        return
    end
    for _, observer in ev.entities do
        if observer.alive and observer.mind == nil and pending_returns[tostring(observer)] == nil then
            sim.entity.despawn({ entity = observer })
        end
    end
end

local function confirm_return(observer: Handle): ()
    local key = tostring(observer)
    local pending = pending_returns[key]
    if pending == nil then
        return
    end
    pending_returns[key] = nil
    local current = pending.mind.player
    if observer.mind ~= nil then
        -- Refused when the batch applied: still observing.
        if current ~= nil then
            offer_on(pending.channel, current, pending.again, "stranded", false)
        end
        return
    end
    sim.entity.despawn({ entity = observer })
    if current == nil then
        return
    end
    if pending.channel == GHOST then
        set_ghost(current, nil, false)
        ui.close_participant({ participant = current, channel = GHOST })
    else
        settle(current, nil)
    end
end

-- Periodic mind-policy pass (ghost offers, living observation, revocation) and
-- 1-tick return-seat confirmation.
function observe.on_timer_fire(ev: TimerFirePayload): ()
    if ev.timer == observe.RETURN_TIMER then
        local observer = ev.scope_entity
        if observer ~= nil then
            confirm_return(observer)
        end
        return
    end
    if ev.timer ~= observe.POLICY_TIMER or round_ended then
        return
    end
    local hint = 1
    for _, mind in sim.query.minds({ current = true }) do
        local player = mind.player
        if player == nil then
            continue
        end
        local is_staff = may(player)
        local body = player.body
        local read = if body ~= nil then sim.body.read(body) else nil
        offer_ghost(player, mind, is_staff, read)
        hint = living_second(hint, mind, player, body, read, is_staff)
        -- A ghost whose body lives again goes back to it, never drifts on.
        local revived = mind.prior
        if ghosting(mind) and current_observing(player, body, read)
            and revived ~= nil and steppable(revived)
        then
            come_back(player)
        end
        if current_observing(player, body, read) and not is_staff and not ghosting(mind) then
            local prior = mind.prior
            if prior ~= nil and steppable(prior) then
                come_back(player)
            else
                retire(player, assert(player.body))
            end
        end
    end
    sim.timer.schedule({
        id = observe.POLICY_TIMER,
        scope = "round",
        delay_seconds = observe.SWEEP_SECONDS,
    })
end

local function reset_state(): ()
    table.clear(wide_positions)
    table.clear(pending_returns)
    table.clear(left_bodies)
    table.clear(waiting_queue)
    table.clear(bodiless)
    trips_state = { round = 0, players = {} }
    living_observe.reset()
end

local function on_round_bootstrap(): ()
    round_ended = false
    reset_state()
end

local function on_round_start(): ()
    round_ended = false
    reset_state()
    sim.timer.schedule({
        id = observe.POLICY_TIMER,
        scope = "round",
        delay_seconds = observe.SWEEP_SECONDS,
    })
end

local function on_round_end(): ()
    round_ended = true
    reset_state()
    sim.timer.cancel({ scope = "round", id = observe.POLICY_TIMER })
end

function observe.install(behavior: Definition): ()
    behavior:handle("round.bootstrap", { kind = "react" }, on_round_bootstrap)
    behavior:handle("round.start", { kind = "react" }, on_round_start)
    behavior:handle("round.end", { kind = "react" }, on_round_end)
    behavior:handle("participant.join.done", { kind = "react" }, on_join)
    behavior:handle("ui.action", { kind = "react" }, on_action)
end

return observe
