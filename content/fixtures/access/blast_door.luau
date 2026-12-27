-- tg code/game/machinery/doors/poddoor.dm:11,16 and door.dm:641-647.
local controller = require("@lib/controller")
local door_crush = require("@lib/door_crush")
local door_order = require("@lib/station_ai/door_order")
local door_pry = require("@lib/access/door_pry")

local content = { id = "blast_door" }

local function completed(ev: DoorOperationDonePayload): ()
    door_order.settled(ev.subject, ev.request_id, ev.success)
    if ev.forced then
        door_pry.done(ev)
    elseif ev.actor == nil then
        controller.door(ev)
    end
end

if sim ~= nil then
    for _, id in { content.id, "shutters" } do
        local def = sim.define("behavior", "lunatic/tfs:" .. id, { prototype = id })
        def:handle("link.message.done", { kind = "react" }, controller.device)
        def:handle("access.permission", { kind = "transform" }, door_order.remote_permission)
        def:handle("door.operation.done", { kind = "react" }, completed)
        def:handle("door.rest", { kind = "react" }, door_crush.at_rest)
    end
end

return content
