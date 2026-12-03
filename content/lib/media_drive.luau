-- A held medium clicked onto a machine's drive goes into its `media` slot
-- (the engine's docs/content-schema/files.md). An occupied or locked slot
-- says so and spends the click; a medium the slot does not take declines,
-- so the click goes on down the engine's click order. Declared receiver rows
-- gate this whole handler: a later held-tool behavior needs its own row.
local media_drive = {}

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

-- Fits the click's implement into its subject's media slot; whether the
-- click is spent. `locked` is the machine's own lock on the slot.
function media_drive.insert(ev: InteractionUsePayload, locked: boolean?): boolean
    local machine, medium = ev.subject, ev.implement
    if medium == nil or not machine:item_slot_accepts("media", medium) then
        return false
    end
    if locked then
        say(ev.actor, sim.msg("lunatic/tfs:lib.media_drive.locked", {}))
        return true
    end
    local standing = machine:item_slot("media")
    if standing ~= nil then
        local thing = standing.name or standing.prototype or "?"
        say(ev.actor, sim.msg("lunatic/tfs:lib.media_drive.occupied", { thing = thing }))
        return true
    end
    local refused = sim.item_slot.insert({ subject = machine, item = medium, slot = "media" })
    if refused == "locked" then
        say(ev.actor, sim.msg("lunatic/tfs:lib.media_drive.locked", {}))
        return true
    end
    return refused == nil
end

-- Declares the drive's click on `definition`: a medium goes in, anything
-- else declines to the next handler and rung.
function media_drive.attach(definition: Definition)
    definition:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload)
            if media_drive.insert(ev) then
                return true
            end
            return { replaced = false }
        end
    )
end

return media_drive
