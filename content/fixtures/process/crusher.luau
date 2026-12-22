-- The crusher's handlers. Each stroke is one `sim.rig.play`; its end orders
-- the next, so every viewer sees the stroke the server crushes on. The crush
-- is a chain of receipts: the load goes, then scrap is made, then it is
-- seated, so a load that cannot be removed leaves no scrap.
local crusher = require("@lib/process/crusher")
local media_drive = require("@lib/media_drive")

local content = { id = "crusher" }

if sim ~= nil then
    local behavior = sim.define("behavior", "lunatic/tfs:crusher", { prototype = content.id })

    -- The crusher each unanswered crush command serves, by token.
    local crushing: { [number]: Handle } = {}
    local last_token = 0

    local function remember(press: Handle): number
        last_token += 1
        crushing[last_token] = press
        return last_token
    end

    -- The crusher a receipt's token names, once, while it still stands.
    local function recall(token: any): Handle?
        if type(token) ~= "number" then
            return nil
        end
        local press = crushing[token]
        crushing[token] = nil
        if press == nil or not press.alive then
            return nil
        end
        return press
    end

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
        if item == nil or item.prototype == crusher.SCRAP then
            return
        end
        -- What the load holds is crushed with it.
        sim.entity.despawn({ entity = item, contents = "destroy", token = remember(press) })
    end

    local function on_crushed(ev: EntityDespawnDonePayload): ()
        local press = recall(ev.token)
        if press == nil or ev.result ~= "done" then
            return
        end
        local at = press.tile
        if at ~= nil then
            sim.entity.spawn({ definition = crusher.SCRAP, at = at, token = remember(press) })
        end
    end

    local function on_scrap(ev: EntitySpawnDonePayload): ()
        local press, scrap = recall(ev.token), ev.entity
        if press == nil or scrap == nil or ev.result ~= "done" then
            return
        end
        sim.entity.transfer({
            entity = scrap,
            to = { holder = press, seat = crusher.SEAT },
            reason = "crushed",
        })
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
    behavior:handle("entity.despawn.done", { kind = "react", issued_by_me = true }, on_crushed)
    behavior:handle("entity.spawn.done", { kind = "react", issued_by_me = true }, on_scrap)
end

return content
