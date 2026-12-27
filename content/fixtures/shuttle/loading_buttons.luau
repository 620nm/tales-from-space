-- One press on the double switch. Only the explicitly wired blast doors or
-- shutters are candidates, even when another copy of the shuttle is next door.
local door_order = require("@lib/station_ai/door_order")
local content = { id = "loading_buttons" }
local REQUEST = "lunatic/tfs:loading_buttons/press"

local function press(ev: InteractionUsePayload): boolean
    if ev.implement ~= nil or ev.gesture ~= "primary" then
        return false
    end
    local offset = ev.click_offset
    if offset == nil then
        sim.message.send({
            recipient = ev.actor,
            message = sim.msg("lunatic/tfs:entity.loading_buttons.choose", {}),
        })
        return true
    end
    for _, endpoint in sim.link.recipients(ev.subject) do
        local at = endpoint.entity.tile
        if at == nil then
            continue
        end
        local prototype = endpoint.entity.prototype
        if prototype ~= "blast_door" and prototype ~= "shutters" then
            continue
        end
        local dx, dy = at.x - ev.at.x, at.y - ev.at.y
        local horizontal = math.abs(dx) > math.abs(dy)
        -- Click offsets use positive y up. Rows increase southward.
        local delta = if horizontal then dx else -dy
        local point = if horizontal then offset.x else offset.y
        if (delta > 0) ~= (point > 0) then
            continue
        end
        local door = sim.door.state(endpoint.entity)
        if door and not door.moving then
            if door.open then
                door_order.motor(endpoint.entity, ev.actor, "close", REQUEST)
            else
                door_order.motor(endpoint.entity, ev.actor, "open", REQUEST)
            end
        end
        break
    end
    return true
end

if sim ~= nil then
    local def = sim.define("behavior", "lunatic/tfs:loading_buttons", { prototype = content.id })
    def:handle("interaction.use", { kind = "replace", route = "interact" }, press)
end
return content
