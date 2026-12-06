-- A held vessel clicked onto a machine's dock goes into its `dock` seat
-- (the engine's docs/bench/vessels.md): `sim.entity.transfer` moves the
-- very vessel, rowed under the reason `docked`. A full dock is not a swap:
-- it says what stands in it and keeps the vessel in hand. tg puts a beaker
-- in a chem heater on the same click (chem_heater.dm:114-127).
--
-- The receiver row gates the handler: only a held item tagged `vessel`
-- reaches it, so a machine with other receiver rows asks `dock.insert`
-- after its own.
local dock = {}

local SEAT = "dock"

-- The dock's receiver row: a held vessel goes in.
function dock.action(): { [string]: any }
    return {
        id = "dock",
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance.insert_vessel",
        held = { fact = "held.tag", value = "vessel" },
        uses_held = true,
    }
end

-- Docks the click's implement in its subject; whether the click is spent.
function dock.insert(ev: InteractionUsePayload): boolean
    local machine, held = ev.subject, ev.implement
    if held == nil or not held.alive or sim.matter_read(held) == nil then
        return false
    end
    local standing = sim.seat.contents(machine, SEAT)[1]
    if standing ~= nil then
        sim.message.send({
            recipient = ev.actor,
            message = sim.msg("lunatic/tfs:lib.dock.occupied", {
                thing = standing.name or standing.prototype or "?",
            }),
        })
        return true
    end
    sim.entity.transfer({ entity = held, to = { holder = machine, seat = SEAT }, reason = "docked" })
    return true
end

-- Declares the dock's click on `definition`: a vessel goes in, anything
-- else declines to the next rung.
function dock.attach(definition: Definition)
    definition:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload)
            if dock.insert(ev) then
                return true
            end
            return { replaced = false }
        end
    )
end

return dock
