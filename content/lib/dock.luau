-- A held vessel clicked onto a machine's dock goes into its `dock` seat
-- (the engine's docs/bench/vessels.md): `sim.entity.transfer` moves the
-- very vessel, rowed under the reason `docked`. A full dock is not a swap:
-- it says what stands in it and keeps the vessel in hand. tg puts a beaker
-- in a chem heater on the same click (chem_heater.dm:114-127).
--
-- Only a held item tagged `vessel` reaches the handler (the receiver
-- row), and each machine's `seats.dock.accepts` admits only that tag, so
-- a sealed tank never docks. A transfer refused anyway (a reservation)
-- tells the clicker it does not fit.
local media_drive = require("@lib/media_drive")

local dock = {}

local SEAT = "dock"

-- Who asked for each pending transfer, by token, to answer a refusal.
local asked: { [number]: Handle } = {}
local next_token = 0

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
    next_token += 1
    asked[next_token] = ev.actor
    sim.entity.transfer({
        entity = held,
        to = { holder = machine, seat = SEAT },
        reason = "docked",
        token = next_token,
    })
    return true
end

-- A refused dock tells whoever clicked; the item stays in their hand.
function dock.answer(ev: EntityTransferDonePayload)
    local token = ev.token
    if type(token) ~= "number" then
        return
    end
    local actor = asked[token]
    asked[token] = nil
    if actor == nil or ev.result ~= "refused" or not actor.alive then
        return
    end
    sim.message.send({
        recipient = actor,
        message = sim.msg("lunatic/tfs:lib.dock.refused", {
            thing = ev.entity.name or ev.entity.prototype or "?",
        }),
    })
end

-- Ejects any vessel standing in `machine`'s dock into `actor`'s free hand
-- or onto `machine.tile`, rowed under the reason `undocked`.
function dock.eject(machine: Handle, actor: Handle?): boolean
    return media_drive.eject(machine, SEAT, actor, nil, nil, "undocked")
end

-- Declares the dock's click on `definition`: a vessel goes in, an optional
-- bare-hand opener handles an empty hand, and anything else declines. A
-- machine `ready` answers false for declines every click.
function dock.attach(
    definition: Definition,
    on_open: ((InteractionUsePayload) -> boolean)?,
    ready: ((Handle) -> boolean)?
)
    definition:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload)
            if ready ~= nil and not ready(ev.subject) then
                return { replaced = false }
            end
            if dock.insert(ev) then
                return true
            end
            if on_open ~= nil and on_open(ev) then
                return true
            end
            return { replaced = false }
        end
    )
    definition:handle("entity.transfer.done", { kind = "react", issued_by_me = true }, dock.answer)
end

function dock.reset(): ()
    asked = {}
    next_token = 0
end

return dock
