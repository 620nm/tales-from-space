-- The manual valve's wheel: a bare-hand click starts the timed swing via
-- `sim.property.set`, plays the valve sound, and voices the landed position
-- when `structure.changed` reports the settled state.
local content = {
    id = "manual_valve",
}

local SOUND_TOGGLE = "valve"
local MSG_OPEN = "lunatic/tfs:structures.manual_valve.open"
local MSG_SHUT = "lunatic/tfs:structures.manual_valve.shut"
local FALLBACK_NAME = "manual valve"

type BoolRow = { value: boolean }
type PendingSwing = { valve: Handle, actor: Handle }

if sim ~= nil then
    local pending: { [string]: PendingSwing } = {}
    local function prune_dead()
        for key, entry in pairs(pending) do
            if not entry.valve.alive then
                pending[key] = nil
            end
        end
    end

    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    behavior:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev: InteractionUsePayload): boolean | { replaced: boolean }
            if ev.gesture ~= "primary" or ev.implement ~= nil then
                return { replaced = false }
            end
            prune_dead()
            local props = sim.property.read(ev.subject, { "on", "switching" })
            if props == nil then
                return { replaced = false }
            end
            local switching = props.switching :: BoolRow?
            if switching ~= nil and switching.value then
                return true
            end
            if ev.subject.tile == nil then
                return true
            end
            local on_row = props.on :: BoolRow?
            if on_row == nil then
                return { replaced = false }
            end
            local next_on = not on_row.value
            if sim.property.set({ subject = ev.subject, values = { on = next_on } }) == nil then
                sim.sound.play({ sound = SOUND_TOGGLE, at = ev.at })
                pending[tostring(ev.subject)] = { valve = ev.subject, actor = ev.actor }
            end
            return true
        end
    )

    behavior:handle("structure.changed", { kind = "react" }, function(ev: StructureChangedPayload)
        if ev.previous == ev.state then
            return
        end
        local key = tostring(ev.structure)
        local entry = pending[key]
        pending[key] = nil
        if entry == nil or not entry.actor.alive then
            return
        end
        local msg_key = if ev.state == "open"
            then MSG_OPEN
            elseif ev.state == "shut" then MSG_SHUT
            else nil
        if msg_key == nil then
            return
        end
        sim.message.send({
            recipient = entry.actor,
            message = sim.msg(msg_key, {
                machine = ev.structure.name or FALLBACK_NAME,
            }),
        })
    end)

    behavior:handle("entity.despawn.done", { kind = "react" }, function(_ev: EntityDespawnDonePayload)
        prune_dead()
    end)
end

return content
