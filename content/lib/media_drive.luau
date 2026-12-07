-- A held medium clicked onto a machine's drive goes into its `drive` seat
-- (the engine's docs/content-schema/files.md). An occupied or locked seat
-- says so and spends the click; a medium the slot does not take declines,
-- so the click goes on down the engine's click order. Declared receiver rows
-- gate this whole handler: a later held-tool behavior needs its own row.
local media_drive = {}

local HAND_SEATS = { "left_grasper", "right_grasper" }

-- The drive's receiver row: a medium its seat's `accepts.tags` names.
function media_drive.action(tag: string): { [string]: any }
    return {
        id = "insert_media",
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance.insert_disk",
        held = { fact = "held.tag", value = tag },
        uses_held = true,
    }
end

-- An empty hand's row on a drive whose own panel answers that click: the
-- receiver rows gate every `interaction.use`, so without it the bare click
-- (and its `interaction.use.done`) would be refused. Captioned as the
-- capabilities' panel verb (`capabilities.luau`), the row the engine shows.
function media_drive.panel_action(): { [string]: any }
    return {
        id = "panel",
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance.view_interface",
        held = { fact = "held.present", value = "false" },
    }
end

local function say(actor: Handle, message: Message)
    sim.message.send({ recipient = actor, message = message })
end

-- Which hand seat on `actor` currently holds `item`, if any.
function media_drive.hand_holding(actor: Handle, item: Handle): string?
    for _, seat in ipairs(HAND_SEATS) do
        if sim.seat.contents(actor, seat)[1] == item then
            return seat
        end
    end
    return nil
end

-- The first empty hand seat on a controllable body: the active hand, then
-- `preferred`, then the rest in seat order.
function media_drive.free_hand(actor: Handle, preferred: string?): string?
    local body = sim.body.read(actor)
    if
        body == nil
        or not body.controllable
        or body.plan == "observer"
        or body.plan == "room_observer"
    then
        return nil
    end
    -- `sim.inventory` carries the zero-based active hand beside its rows.
    local listing: any = sim.inventory(actor, { nested = false })
    local order: { string } = {}
    local active = HAND_SEATS[(tonumber(listing.active_hand) or 0) + 1]
    if active ~= nil then
        table.insert(order, active)
    end
    if preferred ~= nil and (preferred == "left_grasper" or preferred == "right_grasper") then
        table.insert(order, preferred)
    end
    for _, seat in ipairs(HAND_SEATS) do
        table.insert(order, seat)
    end
    for _, seat in ipairs(order) do
        if sim.seat.contents(actor, seat)[1] == nil then
            return seat
        end
    end
    return nil
end

-- Ejects the occupant of `holder`'s `seat` into `actor`'s free hand (if any),
-- else onto `holder.tile`, `actor.tile`, or `fallback_at`.
function media_drive.eject(
    holder: Handle,
    seat: string,
    actor: Handle?,
    fallback_at: TileAddress?,
    preferred_hand: string?,
    reason: string?
): boolean
    local occupant = sim.seat.contents(holder, seat)[1]
    if occupant == nil then
        return false
    end
    local why = reason or "media_eject"
    local hand = if actor ~= nil then media_drive.free_hand(actor, preferred_hand) else nil
    if hand ~= nil and actor ~= nil then
        sim.entity.transfer({
            entity = occupant,
            to = { holder = actor, seat = hand },
            reason = why,
        })
        return true
    end
    local landing = holder.tile or (if actor ~= nil then actor.tile else nil) or fallback_at
    if landing == nil then
        return false
    end
    sim.entity.transfer({
        entity = occupant,
        to = landing,
        reason = why,
    })
    return true
end

-- Fits the click's implement into its subject's drive seat; whether the
-- click is spent. `locked` is the machine's own lock on the seat.
function media_drive.insert(ev: InteractionUsePayload, locked: boolean?): boolean
    local machine, medium = ev.subject, ev.implement
    if medium == nil or not machine:item_slot_accepts("media", medium) then
        return false
    end
    if locked then
        say(ev.actor, sim.msg("lunatic/tfs:lib.media_drive.locked", {}))
        return true
    end
    local standing = sim.seat.contents(machine, "drive")[1]
    if standing ~= nil then
        local thing = standing.name or standing.prototype or "?"
        say(ev.actor, sim.msg("lunatic/tfs:lib.media_drive.occupied", { thing = thing }))
        return true
    end
    sim.entity.transfer({
        entity = medium,
        to = { holder = machine, seat = "drive" },
        reason = "media_insert",
    })
    return true
end

-- Declares the drive's click on `definition`: a medium goes in, an optional
-- bare-hand opener handles an empty hand, and anything else declines.
function media_drive.attach(definition: Definition, on_open: ((InteractionUsePayload) -> boolean)?)
    definition:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload)
            if media_drive.insert(ev) then
                return true
            end
            if on_open ~= nil and on_open(ev) then
                return true
            end
            return { replaced = false }
        end
    )
end

return media_drive
