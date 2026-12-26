local climbing = require("@lib/climbing")
local closet_data = require("@lib/closets/data")
local closing = require("@lib/closets/closing")
local strip = require("@lib/strip")

local body_drag = {}

-- tg's timed placement delay (code/modules/recycling/disposal/bin.dm:225).
local LAY_BODY_SECS = 2.0
local LAY_SURFACES: { [string]: boolean } = {
    optable = true,
}

type LayAttempt = {
    serial: number,
    expires_tick: number,
}

type PendingLay = {
    request: RequestId,
    actor: Handle,
    body: Handle,
    onto: Handle,
}

local next_lay_serial = 0
local laying_actors: { [string]: LayAttempt } = {}
local pending_lays: { PendingLay } = {}

local function same_tile(left: TileAddress?, right: TileAddress?): boolean
    if left == nil or right == nil then
        return false
    end
    return left.instance == right.instance
        and left.x == right.x
        and left.y == right.y
        and left.z == right.z
end

-- How far apart two tiles lie, the same after their floor has moved or turned.
local function apart(left: TileAddress, right: TileAddress): number?
    if left.instance ~= right.instance or left.z ~= right.z then
        return nil
    end
    local dx, dy = left.x - right.x, left.y - right.y
    return dx * dx + dy * dy
end

local function adjacent(left: Handle, right: Handle): boolean
    local left_tile = left.tile
    local right_tile = right.tile
    if left_tile == nil or right_tile == nil then
        return false
    end
    if left_tile.instance ~= right_tile.instance or left_tile.z ~= right_tile.z then
        return false
    end
    local dx = left_tile.x - right_tile.x
    local dy = left_tile.y - right_tile.y
    return dx >= -1 and dx <= 1 and dy >= -1 and dy <= 1
end

local function lay_actor_ready(actor: Handle): boolean
    if actor.alive ~= true then
        return false
    end
    local body = sim.body.read(actor)
    if body == nil or body.plan == "observer" or body.plan == "room_observer" then
        return false
    end
    if not body.controllable or not body.animate then
        return false
    end
    for _, id in body.thresholds do
        if id == "dead" or id == "undone" or id == "crit" or id == "unconscious" then
            return false
        end
    end
    return true
end

local function is_colliding_body(entity: Handle): boolean
    if entity.alive ~= true then
        return false
    end
    local body = sim.body.read(entity)
    if body == nil then
        return false
    end
    return body.plan ~= "observer" and body.plan ~= "room_observer"
end

-- Check both native walkability/animate occupancy and corpses, since
-- `tile_state.body_occupied` only checks animate bodies.
local function lay_blocked(dest: TileAddress, body: Handle): boolean
    local state = sim.tile_state(dest, body)
    if state == nil or not state.walkable or state.body_occupied then
        return true
    end
    local dest_inst, dest_x, dest_y, dest_z = dest.instance, dest.x, dest.y, dest.z
    for _, other in sim.query.range(dest, 0, {}) do
        if other ~= body then
            local tile = other.tile
            if
                tile ~= nil
                and tile.instance == dest_inst
                and tile.x == dest_x
                and tile.y == dest_y
                and tile.z == dest_z
                and is_colliding_body(other)
            then
                return true
            end
        end
    end
    return false
end

local function finish_lay(actor: Handle, body: Handle, onto: Handle): ()
    local facts: BodyFacts = { resting = true }
    local facing = onto.facing
    if facing ~= nil then
        facts.facing = facing
    end
    sim.body.set_facts({ entity = body, facts = facts })
    if body.pulled_by ~= nil then
        sim.pull.release({ target = body })
    end
    local body_name = body.name or "someone"
    local onto_name = onto.name or "surface"
    if actor.alive == true then
        sim.message.send({
            recipient = actor,
            message = sim.msg("lunatic/tfs:lib.lay_body.done", {
                body = body_name,
                onto = onto_name,
            }),
        })
    end
    if body ~= actor then
        local actor_name = actor.name or "someone"
        sim.message.send({
            recipient = body,
            message = sim.msg("lunatic/tfs:lib.lay_body.done_target", {
                who = actor_name,
                onto = onto_name,
            }),
        })
    end
end

local function begin_lay(ev: InteractionDragPayload): boolean
    local actor = ev.actor
    local body = ev.subject
    local onto = ev.target
    if not lay_actor_ready(actor) or not is_colliding_body(body) or onto.alive ~= true then
        return false
    end
    local body_tile = body.tile
    local dest = onto.tile
    if body_tile == nil or dest == nil then
        return false
    end

    local actor_key = tostring(actor)
    local now = sim.tick()
    local existing = laying_actors[actor_key]
    if existing ~= nil and existing.expires_tick > now then
        sim.message.send({
            recipient = actor,
            message = sim.msg("lunatic/tfs:lib.lay_body.busy", {}),
        })
        return true
    end

    local already_there = same_tile(body_tile, dest)
    local reach = apart(body_tile, dest)
    if not already_there and lay_blocked(dest, body) then
        sim.message.send({
            recipient = actor,
            message = sim.msg("lunatic/tfs:lib.lay_body.no_room", {}),
        })
        return true
    end

    next_lay_serial += 1
    local serial = next_lay_serial
    laying_actors[actor_key] = {
        serial = serial,
        expires_tick = now + sim.ticks(LAY_BODY_SECS) + sim.tick_hz(),
    }

    local spawned = pcall(function()
        sim.spawn_task(actor, function()
            local outcome = sim.do_after(actor, LAY_BODY_SECS, {
                subject = body,
                stationary = true,
                target_stationary = true,
            })
            local active = laying_actors[actor_key]
            if active ~= nil and active.serial == serial then
                laying_actors[actor_key] = nil
            end
            if outcome ~= "ok" then
                return
            end
            if not lay_actor_ready(actor) or not is_colliding_body(body) or onto.alive ~= true then
                return
            end
            if not adjacent(actor, body) or not adjacent(actor, onto) then
                return
            end
            -- Where the surface is now: a deck may have taken them all elsewhere.
            local live_onto_tile = onto.tile
            local live_body_tile = body.tile
            if
                live_onto_tile == nil
                or live_body_tile == nil
                or apart(live_body_tile, live_onto_tile) ~= reach
            then
                return
            end
            local on_dest = same_tile(live_body_tile, live_onto_tile)
            if not on_dest and lay_blocked(live_onto_tile, body) then
                return
            end
            if on_dest then
                finish_lay(actor, body, onto)
                return
            end
            local request: RequestId? = nil
            local issued = pcall(function()
                request = sim.entity.transfer({ entity = body, to = live_onto_tile })
            end)
            if not issued or request == nil then
                return
            end
            pending_lays[#pending_lays + 1] = {
                request = request,
                actor = actor,
                body = body,
                onto = onto,
            }
        end)
    end)
    if not spawned then
        local active = laying_actors[actor_key]
        if active ~= nil and active.serial == serial then
            laying_actors[actor_key] = nil
        end
        return false
    end

    local body_name = body.name or "someone"
    local onto_name = onto.name or "surface"
    sim.message.send({
        recipient = actor,
        message = sim.msg("lunatic/tfs:lib.lay_body.start", {
            body = body_name,
            onto = onto_name,
        }),
    })
    if body ~= actor then
        local actor_name = actor.name or "someone"
        sim.message.send({
            recipient = body,
            message = sim.msg("lunatic/tfs:lib.lay_body.start_target", {
                who = actor_name,
                onto = onto_name,
            }),
        })
    end
    return true
end

local function entry_context_ready(actor: Handle, body: Handle, receiver: Handle): boolean
    if
        not lay_actor_ready(actor)
        or body.alive ~= true
        or receiver.alive ~= true
        or receiver.state ~= "open"
        or sim.body.read(body) == nil
    then
        return false
    end
    return adjacent(actor, body) and adjacent(actor, receiver) and adjacent(body, receiver)
end

local function begin_entry(ev: InteractionDragPayload): boolean
    local actor = ev.actor
    local body = ev.subject
    local receiver = ev.target
    if not entry_context_ready(actor, body, receiver) then
        return false
    end

    -- tg allows four seconds to hide or stuff a living body
    -- (`code/game/objects/structures/crates_lockers/closets.dm:987-1020`).
    local spawned = pcall(function()
        sim.spawn_task(actor, function()
            local outcome = sim.do_after(actor, 4.0, {
                subject = body,
                stationary = true,
                target_stationary = true,
                subject_stationary = true,
            })
            if outcome ~= "ok" or not entry_context_ready(actor, body, receiver) then
                return
            end
            if not closing.expect(receiver, actor, body) then
                return
            end
            -- A body stuffed in by another is paralyzed before it is moved
            -- (`closets.dm:1012-1014`); one that hides itself is not.
            if actor ~= body then
                body:hold_posture("knockdown", closet_data.stuff_knockdown_seconds)
            end
            -- The close's veto refuses silently; say why here, where a send is legal.
            closing.tell_refusal(actor, receiver, false)
            -- The gather admits the expected body, standing beside or on the tile.
            sim.container.close({ container = receiver })
        end)
    end)
    if not spawned then
        return false
    end

    local key = if actor == body
        then "lunatic/tfs:lib.body_drag.hide_start"
        else "lunatic/tfs:lib.body_drag.stuff_start"
    sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    return true
end

function body_drag.on_drag(ev: InteractionDragPayload): { replaced: boolean }
    local receiver = ev.target
    if sim.body.read(ev.subject) == nil then
        return { replaced = false }
    end
    if receiver == ev.actor and ev.subject ~= ev.actor and is_colliding_body(ev.subject) then
        return { replaced = strip.open(ev.actor, ev.subject) }
    end
    local prototype = receiver.prototype
    if type(prototype) ~= "string" then
        return { replaced = false }
    end

    if LAY_SURFACES[prototype] then
        return { replaced = begin_lay(ev) }
    end
    if receiver.state == "open" and closet_data.family_of(prototype) ~= nil then
        return { replaced = begin_entry(ev) }
    end
    if
        receiver.state == "closed"
        and climbing.supports(receiver)
        and ev.actor == ev.subject
    then
        return { replaced = climbing.begin(ev.actor, receiver) }
    end
    return { replaced = false }
end

function body_drag.on_transfer_done(ev: EntityTransferDonePayload): ()
    local matched: PendingLay? = nil
    for index = #pending_lays, 1, -1 do
        local entry = pending_lays[index]
        if entry.request == ev.request then
            matched = entry
            table.remove(pending_lays, index)
            break
        end
    end
    if matched == nil or ev.result ~= "done" then
        return
    end
    local body = matched.body
    local onto = matched.onto
    if body.alive ~= true or onto.alive ~= true then
        return
    end
    if not same_tile(onto.tile, body.tile) then
        return
    end
    finish_lay(matched.actor, body, onto)
end

function body_drag.reset(): ()
    next_lay_serial = 0
    laying_actors = {}
    pending_lays = {}
end

return body_drag
