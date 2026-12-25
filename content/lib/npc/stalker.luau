-- Behavior for the stalker_devil hostile NPC: extends the devil body with a
-- real damage-dealing swing so the hunter example injures prey rather than
-- only playing an animation.
local stalker = {}

local ATTACK = "attack"
local DEAD = "dead"
local SWING_BRUTE = 20

local function on_attack_swing(ev: AttackSwingPayload): boolean
    sim.appearance.set_state({ entity = ev.actor, state = ATTACK })
    local target = ev.target
    if target ~= nil and sim.body.read(target) ~= nil then
        sim.damage.apply({ target = target, amounts = { brute = SWING_BRUTE } })
    end
    return true
end

local function on_threshold_done(ev: BodyThresholdDonePayload): ()
    local body = ev.body
    local snapshot = sim.body.read(body)
    if snapshot == nil then
        return
    end
    local dead = table.find(snapshot.thresholds, DEAD) ~= nil
    sim.body.set_facts({
        entity = body,
        facts = {
            animate = not dead,
            controllable = not dead,
            grasping = not dead,
            label = if dead then "Dead" else "",
        },
    })
end

function stalker.register(): ()
    local behavior = sim.define("behavior", "lunatic/tfs:stalker_devil", {
        prototype = "stalker_devil",
    })
    behavior:handle("attack.swing", { kind = "replace", route = "attack" }, on_attack_swing)
    behavior:handle("body.threshold.done", { kind = "react", route = "threshold" }, on_threshold_done)
end

return stalker
