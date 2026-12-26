-- A hand or a controller holds the leaf. Only a bump starts a timed opening.
local controller = require("@lib/controller")
local door_pry = require("@lib/access/door_pry")
local windoor_panel = require("@lib/access/windoor_panel")
local hold = require("@lib/access/windoor_hold")
local sides = require("@lib/access/windoor_sides")
local door_order = require("@lib/station_ai/door_order")

local content = { id = "windoor" }

type UseResult = boolean | { replaced: boolean }

local CLICK = "lunatic/tfs:windoor/click"
local CONTROL = "lunatic/tfs:windoor/device/"
local DAMAGED = "lunatic/tfs:windoor_damaged"
local OVERRIDE = "lunatic/tfs:windoor_override"
local EXAMINE_PANEL_OPEN = "lunatic/tfs:entity.windoor.examine_panel_open"
local EXAMINE_PANEL_SHUT = "lunatic/tfs:entity.windoor.examine_panel_shut"
local EXAMINE_SMOKING = "lunatic/tfs:entity.windoor.examine_smoking"
local EXAMINE_LEVER = "lunatic/tfs:entity.windoor.examine_lever"

local function damaged(leaf: Handle): boolean
    return sim.field.get(leaf, DAMAGED) == true
end

local function permission(ev: AccessPermissionPayload): { allowed: boolean }
    return {
        allowed = not damaged(ev.subject)
            and (ev.actor == nil or ev.allowed or sides.authorizes(ev) or door_order.authorizes(ev)),
    }
end

local function controlled(leaf: Handle, operation: "open" | "close", id: string): DoorRefusal?
    -- Guest ids are up to 64 bytes. Keep their entire namespace separate
    -- from automatic and hand requests, even when the guest copies an id.
    if operation == "close" then
        -- Only successful rest retires the wait. Either obstruction
        -- check can still refuse this close.
        return sim.door.close({ subject = leaf, request_id = CONTROL .. id })
    end
    local door = sim.door.state(leaf)
    if door and door.powered and not door.moving and not damaged(leaf) then
        -- Open at rest produces no motor fact and supersedes a queued timer.
        hold.cancel(leaf, sim.tick())
    end
    return sim.door.open({ subject = leaf, request_id = CONTROL .. id })
end

local function done(ev: DoorOperationDonePayload): ()
    door_order.settled(ev.subject, ev.request_id, ev.success)
    if ev.success and ev.operation == "open" and ev.subject.alive then
        hold.opened(ev.subject)
    end
    -- A crowbar pry the motor refused at apply (a body in the edge, a latch).
    if ev.request_id == door_pry.REQUEST_ID and not ev.success and ev.actor ~= nil then
        sim.message.send({
            recipient = ev.actor,
            message = sim.msg("lunatic/tfs:items.crowbar.you_lose_your_grip_on", {}),
        })
    end
    if ev.forced then
        door_pry.done(ev)
    elseif ev.request_id == CLICK then
        if ev.actor and ev.reason == "denied" and ev.operation == "open" then
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg("lunatic/tfs:entity.airlock.access_denied", {}),
            })
        end
    elseif ev.request_id:sub(1, #CONTROL) == CONTROL then
        controller.door(ev, ev.request_id:sub(#CONTROL + 1))
    else
        hold.reply(ev)
    end
end

-- tg code/game/machinery/doors/windowdoor.dm:372-385. The damaged board
-- stays with this leaf. Its timer survives the user leaving with the card.
local function override(leaf: Handle, card: Handle, at: TileAddress): ()
    if (card.uses or 0) < 1 or damaged(leaf) then
        return
    end
    if sim.timer.schedule({ id = OVERRIDE, scope = leaf, delay_seconds = 0.6, payload = nil }) ~= nil then
        return
    end
    if sim.field.set({ entity = leaf, key = DAMAGED, value = true }) ~= nil then
        sim.timer.cancel({ id = OVERRIDE, scope = leaf })
        return
    end
    hold.cancel(leaf, sim.tick())
    local variant = 1 + (sim.random_for("windoor_spark", leaf) * 4) // 1
    sim.sound.play({ sound = "windoor_spark_" .. variant, at = at })
    sim.visual.emit({ effect = "lunatic/tfs:windoor_spark", at = at })
end

local function finish_override(ev: TimerFirePayload): ()
    local leaf = ev.scope_entity
    if leaf == nil or not leaf.alive or not damaged(leaf) then
        return
    end
    local door = sim.door.state(leaf)
    if door and not door.open and not door.moving then
        sim.door.open({ subject = leaf, request_id = OVERRIDE, force = true })
    end
end

-- tg windowdoor.dm:468-482: a crowbar on a dark leaf moves it at once with
-- no wait, opening a shut leaf and shutting an open one.
-- `done` tells the actor when the motor refuses it.
local function pry(leaf: Handle, actor: Handle, door: DoorState): UseResult
    if door.open then
        sim.door.close({ subject = leaf, request_id = door_pry.REQUEST_ID, actor = actor, force = true })
    else
        sim.door.open({ subject = leaf, request_id = door_pry.REQUEST_ID, actor = actor, force = true })
    end
    return true
end

-- The panel (tg door.dm:152-154), then a burned board and a circuit to
-- lever out of an open leaf (windowdoor.dm:387-393).
local function examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local leaf = ev.subject
    if leaf == nil then
        return { lines = lines }
    end
    local panel = windoor_panel.is_open(leaf)
    lines[#lines + 1] = {
        key = "windoor_panel",
        message = sim.msg(if panel then EXAMINE_PANEL_OPEN else EXAMINE_PANEL_SHUT, {}),
    }
    if damaged(leaf) then
        lines[#lines + 1] = { key = "windoor_smoking", message = sim.msg(EXAMINE_SMOKING, {}) }
    end
    local door = sim.door.state(leaf)
    if panel and door and door.open then
        lines[#lines + 1] = { key = "windoor_lever", message = sim.msg(EXAMINE_LEVER, {}) }
    end
    return { lines = lines }
end

local function use(ev: InteractionUsePayload): UseResult
    local leaf, tool = ev.subject, ev.implement
    local door = sim.door.state(leaf)
    if door == nil or door.moving then
        return { replaced = false }
    end
    if tool and tool.prototype == "doorjack" then
        if not door.open and sim.custody.holder(tool) == ev.actor then
            override(leaf, tool, ev.at)
        end
        return true
    end
    -- tg's crowbar_act pries a dark leaf before it reaches the panel.
    if tool and tool.prototype == "crowbar" and not door.powered then
        return pry(leaf, ev.actor, door)
    end
    -- The panel and the circuit behind it need no power (windowdoor.dm:396-453).
    if tool and tool.prototype == "screwdriver" then
        return windoor_panel.toggle(leaf, ev.actor, door)
    end
    if tool and tool.prototype == "crowbar" and door.open and windoor_panel.is_open(leaf) then
        return windoor_panel.extract(ev, damaged)
    end
    if not door.powered and tool then
        return { replaced = false }
    end
    if damaged(leaf) then
        sim.message.send({ recipient = ev.actor, message = sim.msg("lunatic/tfs:entity.windoor.damaged", {}) })
        return true
    end

    -- Accepted hand activation clears the wait even when the motor
    -- cannot move (tg door.dm:331-352, windowdoor.dm:458-461).
    local requirements = sim.access.requirement_of(leaf)
    local requirement = if requirements then requirements.door else nil
    local allowed = requirement == nil or sim.access.check({ actor = ev.actor, requires = requirement }).allowed
    local grant = not allowed and sides.free(leaf, ev.actor, door)
    if allowed or grant then
        hold.manual(leaf, sim.tick())
    end
    if not door.powered then
        sim.message.send({ recipient = ev.actor, message = sim.msg("lunatic/tfs:entity.windoor.unpowered", {}) })
    else
        sides.click(leaf, ev.actor, door.open, grant, CLICK)
    end
    return true
end

if sim ~= nil then
    hold.register()
    sides.register()
    windoor_panel.register()
    sim.define("entity_field", DAMAGED, { schema = "bool", replicate = "server" })
    local timer = sim.define("timer", OVERRIDE, { scope = "entity" })
    timer:handle("timer.fire", { kind = "react" }, finish_override)

    for _, id in { content.id, "windoor_secure" } do
        local def = sim.define("behavior", "lunatic/tfs:" .. id, { prototype = id })
        def:handle("link.message.done", { kind = "react" }, function(ev: LinkMessageDonePayload)
            controller.device(ev, controlled)
        end)
        def:handle("latch.changed", { kind = "react" }, sides.latched)
        def:handle("entity.initialize.done", { kind = "react" }, sides.initialize)
        def:handle("door.operation.done", { kind = "react" }, done)
        def:handle("door.rest", { kind = "react" }, hold.rest)
        def:handle("access.permission", { kind = "transform" }, permission)
        def:handle("interaction.use", { kind = "replace", route = "interact" }, use)
        def:handle("structure.replace.done", { kind = "react" }, windoor_panel.extracted)
        def:handle("examine.lines", { kind = "transform" }, examine)
    end
end

return content
