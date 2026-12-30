-- Human life-pass ordering, callback-local body reuse, and tow eligibility.
local blood_harmony = require("@lib/medical/blood_harmony")
local body_heat = require("@lib/medical/body_heat")
local radiation_sickness = require("@lib/medical/radiation_sickness")
local host_illness = require("@lib/medical/host_illness")
local airborne = require("@lib/medical/airborne")
local wading = require("@lib/wading")

local human_life = {}

local STOP: { [string]: boolean } = { dead = true, undone = true }
local HOLD: { [string]: boolean } = { crit = true }
table.freeze(STOP)
table.freeze(HOLD)
human_life.STOP = STOP
human_life.HOLD = HOLD

local function can_pull(actor: Handle, body_facts: BodyRead?): boolean
    if actor.alive ~= true then
        return false
    end
    local snapshot = if body_facts ~= nil then body_facts else sim.body.read(actor)
    if snapshot == nil then
        return false
    end
    if snapshot.plan == "observer" or snapshot.plan == "room_observer" then
        return false
    end
    if not snapshot.controllable or not snapshot.animate then
        return false
    end
    for _, id in snapshot.thresholds do
        if STOP[id] or HOLD[id] or id == "unconscious" then
            return false
        end
    end
    return true
end
human_life.can_pull = can_pull

function human_life.on_life(ev: MobLifePayload): ()
    local body = ev.entity
    local body_state = blood_harmony.on_life(ev)
    body_heat.on_life(ev, body_state)
    radiation_sickness.on_life(ev, body_state)
    local life_fields, body_facts, life_sockets, sockets_read = host_illness.on_life(ev, body_state)
    airborne.on_life(ev, life_fields, body_facts, life_sockets, sockets_read)
    wading.on_life(ev)
    if body.pulling ~= nil and not can_pull(body, body_facts) then
        sim.pull.release({ puller = body })
    end
end

return human_life
