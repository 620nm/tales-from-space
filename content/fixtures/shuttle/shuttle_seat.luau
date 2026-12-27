-- Roster wiring for `shuttle_seat` (lib/seats.luau).
local seats = require("@lib/seats")

local content = { id = "shuttle_seat" }
if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:shuttle_seat", { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload): ()
        seats.dress(ev.entity)
    end)
    behavior:handle("structure.changed", { kind = "react" }, function(ev: StructureChangedPayload): ()
        seats.dress(ev.structure)
    end)
    behavior:handle("body.fasten.changed", { kind = "react", route = "lifecycle" }, seats.on_fasten_changed)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev)
        local seat = ev.subject
        if ev.implement ~= nil or (seat.state ~= seats.OCCUPIED and seat.fastened_body == nil) then
            return { replaced = false }
        end
        seats.unbuckle(ev.actor, seat)
        return true
    end)
end
return content
