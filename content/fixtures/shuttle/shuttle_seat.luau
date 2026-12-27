-- Roster wiring for `shuttle_seat` (lib/seats.luau).
local seats = require("@lib/seats")

local content = { id = "shuttle_seat" }
if sim ~= nil then
    sim.define("entity_field", seats.FIELD, { schema = "entity", replicate = "server" })
    sim.define("entity_field", seats.SITTER_FIELD, { schema = "entity", replicate = "server" })
    local check = sim.define("timer", seats.CHECK_TIMER, { scope = "entity" })
    check:handle("timer.fire", { kind = "react" }, seats.on_check)
    local behavior = sim.define("behavior", "lunatic/tfs:shuttle_seat", { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload): ()
        seats.dress(ev.entity)
    end)
    behavior:handle("structure.changed", { kind = "react" }, function(ev: StructureChangedPayload): ()
        seats.dress(ev.structure)
    end)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev)
        local seat = ev.subject
        if ev.implement ~= nil or seat.state ~= seats.OCCUPIED then
            return { replaced = false }
        end
        seats.unbuckle(ev.actor, seat)
        return true
    end)
end
return content
