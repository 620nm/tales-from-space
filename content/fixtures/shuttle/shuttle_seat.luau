-- Roster wiring for `shuttle_seat` (lib/seats.luau).
local seats = require("@lib/seats")

local content = { id = "shuttle_seat" }
if sim ~= nil then
    sim.define("entity_field", seats.FIELD, { schema = "entity", replicate = "server" })
    sim.define("entity_field", seats.SITTER_FIELD, { schema = "entity", replicate = "server" })
    sim.define("tag", seats.TAG, {})
    local behavior = sim.define("behavior", "lunatic/tfs:shuttle_seat", { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload): ()
        seats.dress(ev.entity)
    end)
    behavior:handle("entity.location.changed", { kind = "react" }, seats.on_moved)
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
