-- The crusher's handlers. Each stroke is one `sim.rig.play`; its end orders
-- the next, so every viewer sees the stroke the server crushes on. The
-- crush destroys the load and leaves nothing.
local crusher = require("@lib/process/crusher")
local media_drive = require("@lib/media_drive")

local content = { id = "crusher" }

if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:crusher", { prototype = content.id })

    local function toggle(press: Handle, at: TileAddress): ()
        if press.state == crusher.STRIKE then
            -- Cuts the stroke: a cue still ahead never comes.
            sim.appearance.set_state({ entity = press, state = crusher.IDLE })
        else
            sim.rig.play({ entity = press, state = crusher.STRIKE })
        end
        sim.sound.play({ sound = crusher.SWITCH_SOUND, at = at })
    end

    local function set_down(press: Handle, item: Handle, actor: Handle): ()
        local standing = sim.seat.contents(press, crusher.SEAT)[1]
        if standing ~= nil then
            sim.message.send({
                recipient = actor,
                message = sim.msg("lunatic/tfs:structures.crusher.bed_occupied", {
                    thing = standing.name or standing.prototype or "?",
                }),
            })
            return
        end
        sim.entity.transfer({
            entity = item,
            to = { holder = press, seat = crusher.SEAT },
            reason = "crusher_loaded",
        })
    end

    local function use(ev: InteractionUsePayload): boolean | { [string]: any }
        local press, item = ev.subject, ev.implement
        if ev.gesture == "secondary" then
            toggle(press, ev.at)
            return true
        end
        if ev.gesture ~= "primary" then
            return { replaced = false }
        end
        if item ~= nil then
            set_down(press, item, ev.actor)
            return true
        end
        if press.state == crusher.STRIKE then
            return { refused = "lunatic/tfs:structures.crusher.running_refusal" }
        end
        if not media_drive.eject(press, crusher.SEAT, ev.actor, nil, nil, "crusher_unloaded") then
            return { refused = "lunatic/tfs:structures.crusher.bed_empty" }
        end
        return true
    end

    local function on_cue(ev: RigCuePayload): ()
        local press = ev.subject
        if ev.cue ~= crusher.CONTACT_CUE then
            return
        end
        local at = press.tile
        if at ~= nil then
            sim.sound.play({ sound = crusher.CONTACT_SOUND, at = at })
        end
        local item = sim.seat.contents(press, crusher.SEAT)[1]
        if item == nil then
            return
        end
        -- What the load holds is crushed with it.
        sim.entity.despawn({ entity = item, contents = "destroy" })
    end

    local function on_stroke_done(ev: RigPlayDonePayload): ()
        local press = ev.subject
        if press == nil or not press.alive or press.state ~= crusher.STRIKE then
            return
        end
        if ev.result == "done" then
            sim.rig.play({ entity = press, state = crusher.STRIKE })
        elseif ev.result == "refused" then
            -- No stroke is running, so the switch must not read as on.
            sim.appearance.set_state({ entity = press, state = crusher.IDLE })
        end
    end

    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, use)
    behavior:handle("rig.cue", { kind = "react" }, on_cue)
    behavior:handle("rig.play.done", { kind = "react" }, on_stroke_done)
end

return content
