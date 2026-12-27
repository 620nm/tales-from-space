-- tg code/game/machinery/doors/poddoor.dm:11,16 and door.dm:641-647.
local controller = require("@lib/controller")
local door_crush = require("@lib/door_crush")
local door_order = require("@lib/station_ai/door_order")
local door_pry = require("@lib/access/door_pry")

local content = { id = "blast_door" }

-- The linked controller orders without a holder. A wired switch names
-- its operator and checks the leaf's access. A bump has no switch grant.
local function permission(ev: AccessPermissionPayload): { allowed: boolean }
    return { allowed = ev.actor == nil or (ev.allowed and door_order.authorizes(ev)) }
end

local function completed(ev: DoorOperationDonePayload): ()
    if ev.forced then
        door_pry.done(ev)
    elseif ev.actor == nil then
        controller.door(ev)
    end
end

-- A refused or already satisfied order has no successful physical close.
local function crush(ev: DoorRestPayload): ()
    if not ev.success or ev.operation ~= "close" or not ev.subject.alive then
        return
    end
    local at = ev.subject.tile
    if not at then
        return
    end
    local actor = ev.actor
    local mind = if actor and actor.alive then actor.mind else nil
    local closer = { mind = mind, name = if mind then mind.name else nil }
    for _, body in sim.query.range(at, 0, { kind = "body" }) do
        if body.tile == at then
            door_crush.close_on(body, ev.subject, closer)
        end
    end
end

if sim ~= nil then
    for _, id in { content.id, "shutters" } do
        local def = sim.define("behavior", "lunatic/tfs:" .. id, { prototype = id })
        def:handle("link.message.done", { kind = "react" }, controller.device)
        def:handle("access.permission", { kind = "transform" }, permission)
        def:handle("door.operation.done", { kind = "react" }, completed)
        def:handle("door.rest", { kind = "react" }, crush)
    end
end

return content
