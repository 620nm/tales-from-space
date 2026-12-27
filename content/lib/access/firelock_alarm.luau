-- A room is one hub's direct members. Collect orders after the alarm sweep
-- has written them so a clear from one box cannot cancel another's hazard.
local pry = require("@lib/access/firelock_pry")

local firelock_alarm = {}

type Order = { parent: string, motion: DoorMotion }
type Motion = DoorMotion | "hold"
type Room = { leaves: { Handle }, motion: Motion? }

firelock_alarm.ORDER = "lunatic/tfs:air_alarm_firelocks"
firelock_alarm.REOPEN = "lunatic/tfs:firelock_auto_closed"
firelock_alarm.RECHECK = "lunatic/tfs:firelock_recheck"
firelock_alarm.SIREN = "lunatic/tfs:firelock_siren"
local REQUEST = "lunatic/tfs:firelock/alarm"
-- tg code/datums/looping_sounds/machinery_sounds.dm:167-176.
local CLIP_SECONDS = 2.4

local function is_leaf(id: string?): boolean
    return id == "firelock" or id == "firelock_edge"
end

-- A hub holds at most 64 members. Revalidate the route at the time of
-- actuation, including the parent an alarm's answer was sampled under.
local function room(hub: Handle): Room
    local result: Room = { leaves = {} }
    local pending = false
    for _, member in sim.query.link_members(hub) do
        local id = member.base or member.prototype
        if id ~= "air_alarm" and not is_leaf(id) then
            continue
        end
        local link = sim.link_state(member)
        if not link then
            continue
        end
        local online = not link.suspended and sim.is_powered(member)
        if id ~= "air_alarm" then
            if online then
                result.leaves[#result.leaves + 1] = member
            end
        elseif result.motion ~= "close" then
            local order: Order? = sim.field.get(member, firelock_alarm.ORDER)
            if order and order.parent == link.parent then
                if online then
                    result.motion = order.motion
                elseif order.motion == "close" then
                    -- A suspended alarm cannot issue an order. Losing its
                    -- report is also no evidence that its hazard has passed.
                    pending = true
                end
            end
        end
    end
    if pending and result.motion ~= "close" then
        result.motion = "hold"
    end
    return result
end

-- The entire group lights up, including a door that was shut manually.
-- Only a successful alarm closure earns an automatic reopening.
local function drive(leaf: Handle, motion: Motion): ()
    local door = sim.door.state(leaf)
    if not door or not door.powered then
        return
    end
    local active = door.latches.alarm
    -- An offline box can preserve an existing seal, never start a new one.
    if motion == "hold" and not active then
        return
    elseif motion ~= "open" then
        if not active then
            sim.latch.set({ subject = leaf, latch = "alarm", on = true, request_id = REQUEST })
        end
        if door.open and not door.moving and not pry.held(leaf) then
            sim.door.close({ subject = leaf, request_id = REQUEST })
        end
    elseif active and not door.moving then
        if door.open or not sim.field.has(leaf, firelock_alarm.REOPEN) then
            sim.latch.set({ subject = leaf, latch = "alarm", on = false, request_id = REQUEST })
        else
            sim.door.open({ subject = leaf, request_id = REQUEST })
        end
    end
end

-- One sounding leaf for the group (tg firedoor.dm:329-354). Its timer
-- supplies the spatial anchor and stops when the order or route is lost.
function firelock_alarm.siren(ev: TimerFirePayload): ()
    local leaf = ev.scope_entity
    if not leaf or not leaf.alive then
        return
    end
    local link = sim.link_state(leaf)
    local hub = if link and not link.suspended then link.parent_entity else nil
    if not hub then
        return
    end
    local group = room(hub)
    local at = leaf.tile
    if group.motion == "close" and group.leaves[1] == leaf and at then
        local clip = 1 + (sim.random_for("fire_alarm", leaf) * 4) // 1
        sim.sound.play({ sound = "fire_alarm_" .. clip, at = at })
        sim.timer.schedule({ scope = leaf, id = firelock_alarm.SIREN, delay_seconds = CLIP_SECONDS, payload = nil })
    end
end

function firelock_alarm.recheck(ev: TimerFirePayload): ()
    local hub = ev.scope_entity
    if not hub or not hub.alive then
        return
    end
    local group = room(hub)
    local motion = group.motion
    if motion == nil then
        return
    end
    for _, leaf in group.leaves do
        drive(leaf, motion)
    end
    local first = group.leaves[1]
    if motion == "close" and first and not sim.timer.remaining({ scope = first, id = firelock_alarm.SIREN }) then
        sim.timer.schedule({ scope = first, id = firelock_alarm.SIREN, delay_seconds = sim.seconds(1), payload = nil })
    end
end

function firelock_alarm.completed(ev: DoorOperationDonePayload): ()
    local leaf = ev.subject
    if not ev.success or not leaf.alive then
        return
    end
    if ev.request_id == REQUEST and ev.operation == "close" then
        sim.field.set({ entity = leaf, key = firelock_alarm.REOPEN, value = true })
    elseif sim.field.has(leaf, firelock_alarm.REOPEN) then
        sim.field.clear({ entity = leaf, key = firelock_alarm.REOPEN })
    end
end

function firelock_alarm.record(alarm: Handle, parent: string?, motion: DoorMotion?): ()
    local prior: Order? = sim.field.get(alarm, firelock_alarm.ORDER)
    if parent == nil or motion == nil then
        if prior then
            sim.field.clear({ entity = alarm, key = firelock_alarm.ORDER })
        end
    elseif not prior or prior.parent ~= parent or prior.motion ~= motion then
        sim.field.set({ entity = alarm, key = firelock_alarm.ORDER, value = { parent = parent, motion = motion } })
    end
end

-- Coalesce simultaneous surveys into one pass per hub, one tick later.
local function schedule(hub: Handle): ()
    sim.timer.schedule({
        scope = hub,
        id = firelock_alarm.RECHECK,
        key = "room",
        delay_seconds = sim.seconds(1),
        payload = nil,
    })
end

-- A pried door still needs to let go if its only alarm loses power.
function firelock_alarm.suspended(alarm: Handle): ()
    local order: Order? = sim.field.get(alarm, firelock_alarm.ORDER)
    if order and order.motion == "close" then
        local link = sim.link_state(alarm)
        if link and link.parent == order.parent and link.parent_entity then
            schedule(link.parent_entity)
        end
    end
end

function firelock_alarm.queue(link: LinkState, reach: { Handle }?): ()
    local hub = link.parent_entity
    if not hub or not reach then
        return
    end
    for _, member in reach do
        if is_leaf(member.base or member.prototype) then
            schedule(hub)
            return
        end
    end
end

return table.freeze(firelock_alarm)
