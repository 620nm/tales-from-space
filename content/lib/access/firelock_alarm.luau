-- A physical firelock surveys each network interface independently, then
-- coalesces the resulting actuation after an alarm pass.
local areas = require("@lib/areas")
local firelock_program = require("@lib/access/firelock_program")
local firelock_networks = require("@lib/access/firelock_alarm_networks")
local pry = require("@lib/access/firelock_pry")

local firelock_alarm = {}

type Order = firelock_networks.Order
local is_leaf = firelock_networks.is_leaf

firelock_alarm.ORDER = firelock_networks.ORDER
firelock_alarm.SIDES = firelock_networks.SIDES
firelock_alarm.REOPEN = "lunatic/tfs:firelock_auto_closed"
firelock_alarm.RECHECK = "lunatic/tfs:firelock_recheck"
firelock_alarm.SIREN = "lunatic/tfs:firelock_siren"
firelock_alarm.ALARM_IN_AREA = "lunatic/tfs:lib.firelock.alarm_in_area"
local REQUEST = "lunatic/tfs:firelock/alarm"
local ALARM_BROADCAST_RADIUS = 7
-- tg code/datums/looping_sounds/machinery_sounds.dm:167-176.
local CLIP_SECONDS = 2.4

-- Hold preserves an existing alarm latch and retries its interrupted closure
-- after a pry. It cannot start a new closure.
local function drive(leaf: Handle, motion: firelock_program.Motion?): ()
    if motion == nil then
        return
    end
    local door = sim.door.state(leaf)
    if door == nil or not door.powered then
        return
    end
    local active = door.latches.alarm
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

local function schedule(leaf: Handle): ()
    sim.timer.schedule({
        scope = leaf,
        id = firelock_alarm.RECHECK,
        key = "leaf",
        delay_seconds = sim.seconds(1),
        payload = nil,
    })
end

local function sound_if_first(leaf: Handle, danger_leaf: Handle?): ()
    if danger_leaf ~= leaf then
        return
    end
    local door = sim.door.state(leaf)
    local at = leaf.tile
    if door == nil or not door.powered or at == nil then
        return
    end
    local clip = 1 + (sim.random_for("fire_alarm", leaf) * 4) // 1
    sim.sound.play({ sound = "fire_alarm_" .. clip, at = at })
    sim.timer.schedule({ scope = leaf, id = firelock_alarm.SIREN, delay_seconds = CLIP_SECONDS, payload = nil })
end

function firelock_alarm.siren(ev: TimerFirePayload): ()
    local leaf = ev.scope_entity
    if leaf == nil or not leaf.alive then
        return
    end
    local now = firelock_networks.survey(leaf)
    sound_if_first(leaf, now.danger_leaf)
end

function firelock_alarm.recheck(ev: TimerFirePayload): ()
    local leaf = ev.scope_entity
    if leaf == nil or not leaf.alive or not is_leaf(leaf) then
        return
    end
    local now = firelock_networks.survey(leaf)
    local motion = firelock_program.decide(leaf, now.networks, now.cards)
    drive(leaf, motion)
    local source = now.danger_leaf
    if motion == "close" and source ~= nil then
        if not sim.timer.remaining({ scope = source, id = firelock_alarm.SIREN }) then
            sim.timer.schedule({
                scope = source,
                id = firelock_alarm.SIREN,
                delay_seconds = sim.seconds(1),
                payload = nil,
            })
            local at = source.tile
            if at ~= nil then
                local room = areas.name(at)
                if room ~= nil then
                    sim.message.broadcast({
                        at = at,
                        radius = ALARM_BROADCAST_RADIUS,
                        message = sim.msg(firelock_alarm.ALARM_IN_AREA, { area = room }),
                    })
                end
            end
        end
    end
end

function firelock_alarm.initialize(ev: EntityInitializeDonePayload): ()
    local leaf = ev.entity
    if is_leaf(leaf) then
        firelock_program.remember_stock(leaf)
        firelock_networks.observe(leaf)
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

function firelock_alarm.accepted(ev: LinkAcceptDonePayload): ()
    local leaf = ev.self
    if ev.result == "done" and leaf.alive and is_leaf(leaf) then
        if firelock_networks.accepted(leaf, ev.mac) then
            schedule(leaf)
        end
    end
end

function firelock_alarm.released(ev: LinkReleaseDonePayload): ()
    local leaf = ev.self
    if
        ev.result == "done"
        and ev.reason == nil
        and leaf.alive
        and is_leaf(leaf)
        and firelock_networks.released(leaf, ev.mac)
    then
        schedule(leaf)
    end
end

function firelock_alarm.pending(alarm: Handle, parent: string?): ()
    if parent == nil then
        return
    end
    local prior: Order? = sim.field.get(alarm, firelock_alarm.ORDER)
    if prior == nil or prior.parent ~= parent or prior.current then
        sim.field.set({
            entity = alarm,
            key = firelock_alarm.ORDER,
            value = {
                parent = parent,
                motion = if prior ~= nil and prior.parent == parent then prior.motion else nil,
                current = false,
            },
        })
    end
end

function firelock_alarm.record(alarm: Handle, parent: string?, motion: DoorMotion?): ()
    if parent == nil then
        sim.field.clear({ entity = alarm, key = firelock_alarm.ORDER })
        return
    end
    local prior: Order? = sim.field.get(alarm, firelock_alarm.ORDER)
    if prior == nil or prior.parent ~= parent or prior.motion ~= motion or not prior.current then
        sim.field.set({
            entity = alarm,
            key = firelock_alarm.ORDER,
            value = { parent = parent, motion = motion, current = true },
        })
    end
end

function firelock_alarm.queue(link: LinkState, reach: { Handle }?): ()
    local parent = link.parent
    if parent == nil or reach == nil then
        return
    end
    for _, member in reach do
        if is_leaf(member) and firelock_networks.listens(member, parent) then
            schedule(member)
        end
    end
end

function firelock_alarm.suspended(alarm: Handle): ()
    local order: Order? = sim.field.get(alarm, firelock_alarm.ORDER)
    if order == nil then
        return
    end
    firelock_alarm.pending(alarm, order.parent)
    local link = sim.link_state(alarm)
    local hub = if link ~= nil then link.parent_entity else nil
    if hub == nil then
        return
    end
    for _, member in sim.query.link_members(hub) do
        if is_leaf(member) then
            schedule(member)
        end
    end
end

return table.freeze(firelock_alarm)
