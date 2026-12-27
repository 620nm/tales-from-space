-- tg code/game/machinery/doors/firedoor.dm:545-590. A primary pry holds
-- the door while the user stands nearby. A secondary pry lets it go.
local door_pry = require("@lib/access/door_pry")

local firelock_pry = {}

type Hold = { actor: EntityRef?, until_tick: number? }

firelock_pry.HOLD = "lunatic/tfs:firelock_pry"
local SECONDARY = "lunatic/tfs:firelock/release"
local RELEASE_SECONDS = 2 -- firedoor.dm:574

function firelock_pry.use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    local tool = ev.implement
    if not tool or tool.prototype ~= "crowbar" or sim.custody.holder(tool) ~= ev.actor then
        return { replaced = false }
    end
    local door = sim.door.state(ev.subject)
    if not door or door.moving then
        return true
    end
    sim.sound.play({ sound = "crowbar_pry", at = ev.at })
    if door.open then
        sim.door.close({ subject = ev.subject, request_id = door_pry.REQUEST_ID, actor = ev.actor, force = true })
    else
        local request = if ev.gesture == "secondary" then SECONDARY else door_pry.REQUEST_ID
        sim.door.open({ subject = ev.subject, request_id = request, actor = ev.actor, force = true })
    end
    return true
end

function firelock_pry.done(ev: DoorOperationDonePayload): ()
    if not ev.success or not ev.subject.alive then
        return
    end
    if not ev.open then
        if sim.field.has(ev.subject, firelock_pry.HOLD) then
            sim.field.clear({ entity = ev.subject, key = firelock_pry.HOLD })
        end
    elseif ev.forced and ev.actor then
        if ev.request_id == door_pry.REQUEST_ID then
            door_pry.done(ev)
            sim.field.set({ entity = ev.subject, key = firelock_pry.HOLD, value = { actor = ev.actor } })
        elseif ev.request_id == SECONDARY then
            local release = sim.tick() + sim.ticks(RELEASE_SECONDS)
            sim.field.set({ entity = ev.subject, key = firelock_pry.HOLD, value = { until_tick = release } })
        end
    end
end

-- Check at the same time the alarm considers reclosing an open leaf.
function firelock_pry.held(leaf: Handle): boolean
    local hold: Hold? = sim.field.get(leaf, firelock_pry.HOLD)
    if not hold then
        return false
    end
    if hold.until_tick and sim.tick() < hold.until_tick then
        return true
    end
    local holder = if hold.actor then sim.resolve(hold.actor) else nil
    if holder and holder.alive then
        local body = sim.body.read(holder)
        if body and body.posture == "standing" and sim.entity.in_reach(holder, leaf, holder) then
            return true
        end
    end
    sim.field.clear({ entity = leaf, key = firelock_pry.HOLD })
    return false
end

return table.freeze(firelock_pry)
