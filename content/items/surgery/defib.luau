local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local surgery = require("@lib/medical/surgery")
local surgery_tools = require("@lib/medical/surgery_tools")

-- The defibrillator: restarts an arrested heart (`carbon.dm:784-835`,
-- `defib.dm:564-645`). Death latches `deceased` and holds `arrested` on
-- the heart without ruining it, so `organ.failing` stays a genuine
-- `DEFIB_FAIL_FAILING_HEART` refusal. Clicking an open, sawed dead head
-- delegates to `shock_brain` / `reboot_brain` in `@lib/medical/surgery`.
--
-- NOT PORTED: back-worn unit, detachable wielded paddles, cell, safety,
-- and cooldown.
local MAX_REVIVE_BRUTE_DAMAGE = 180
local MAX_REVIVE_FIRE_DAMAGE = 180
local MAX_REVIVE_NON_OXY = 200
local BLOOD_DEAD_BELOW = 2.8
local HALFWAY_CRIT_HEALTH = -50
local MAX_HEAL_CHUNK = 40.0
local CHARGE_PHASE_ONE_S = 3.0
local CHARGE_PHASE_TWO_S = 2.0

local content = {
    id = "defib",
    category = "medical/devices",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.defib.name",
    name = "defibrillator",
    sprite = "defib",
}

local function play_at(sound: string, at: TileAddress?): ()
    if at ~= nil then
        sim.sound.play({ sound = sound, at = at })
    end
end

local function heal_oxy_chunked(patient: Handle, total: number): ()
    local left = total
    while left > 1e-6 do
        local chunk = if left < MAX_HEAL_CHUNK then left else MAX_HEAL_CHUNK
        sim.healing.apply({ target = patient, amounts = { oxy = chunk } })
        left -= chunk
    end
end

local function still_holding(user: Handle, patient: Handle, implement: Handle): boolean
    return user.alive == true
        and patient.alive == true
        and implement.alive == true
        and surgery_tools.active_held(user) == implement
        and user.tile ~= nil
end

-- tg's `can_defib` (`carbon.dm:784-835`): returns nil when shockable.
local function refusal(patient: Handle): Message?
    if patient.alive ~= true then
        return sim.msg("lunatic/tfs:items.defib.cannot_defib", {})
    end
    local body = sim.body.read(patient)
    if body == nil then
        return nil
    end
    if body.animate then
        return sim.msg("lunatic/tfs:items.defib.beating", {})
    end
    if surgery_tools.is_chest_thick_covered(patient) then
        return sim.msg("lunatic/tfs:items.defib.chest_blocked", {})
    end
    local brute = body.pools.brute or 0
    local burn = body.pools.burn or 0
    local tox = body.pools.tox or 0
    if brute >= MAX_REVIVE_BRUTE_DAMAGE or burn >= MAX_REVIVE_FIRE_DAMAGE or (brute + burn + tox) >= MAX_REVIVE_NON_OXY then
        return sim.msg("lunatic/tfs:items.defib.too_severe", {})
    end
    if body.fluid ~= nil and body.fluid <= BLOOD_DEAD_BELOW then
        return sim.msg("lunatic/tfs:items.defib.no_blood", {})
    end
    local sockets = sim.sockets(patient)
    local heart_sock = if sockets ~= nil then sockets.heart else nil
    if heart_sock == nil then
        return sim.msg("lunatic/tfs:items.defib.cannot_defib", {})
    end
    if heart_sock.seated == false then
        return sim.msg("lunatic/tfs:items.defib.no_heart", {})
    end
    local heart = sim.organ(heart_sock.seated)
    if heart == nil or heart.failing then
        return sim.msg("lunatic/tfs:items.defib.heart_failing", {})
    end
    local brain_sock = if sockets ~= nil then sockets.brain else nil
    if brain_sock == nil or brain_sock.seated == false then
        return sim.msg("lunatic/tfs:items.defib.no_brain", {})
    end
    local brain = sim.organ(brain_sock.seated)
    if brain == nil or brain.failing then
        return sim.msg("lunatic/tfs:items.defib.brain_gone", {})
    end
    return nil
end

content.actions = { action_rules.attack("defibrillate") }

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    script_definition:handle("attack.swing", { kind = "replace", route = "attack" }, function(ev)
        local user, patient = ev.actor, ev.target
        local implement = ev.implement
        if sim.body.read(patient) == nil then
            return { replaced = false }
        end
        if implement ~= user and surgery.on_attack_swing(user, patient, implement) then
            return true
        end
        local why = refusal(patient)
        if why ~= nil then
            play_at("defib_failed", ev.at)
            sim.message.send({ recipient = user, message = why })
            return true
        end
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:items.defib.you_charge_the_defibrillator", {}),
        })
        sim.spawn_task(user, function()
            if sim.do_after(user, CHARGE_PHASE_ONE_S, { subject = patient }) ~= "ok" then
                play_at("defib_failed", user.tile)
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.defib.the_paddles_slip", {}),
                })
                return
            end
            if not still_holding(user, patient, implement) then
                play_at("defib_failed", user.tile)
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.defib.the_paddles_slip", {}),
                })
                return
            end
            play_at("defib_charge", user.tile)
            if sim.do_after(user, CHARGE_PHASE_TWO_S, { subject = patient }) ~= "ok" then
                play_at("defib_failed", user.tile)
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.defib.the_paddles_slip", {}),
                })
                return
            end
            if not still_holding(user, patient, implement) then
                play_at("defib_failed", user.tile)
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.defib.the_paddles_slip", {}),
                })
                return
            end
            local still = refusal(patient)
            if still ~= nil then
                play_at("defib_failed", user.tile)
                sim.message.send({ recipient = user, message = still })
                return
            end
            play_at("defib_zap", user.tile)
            local body = sim.body.read(patient)
            if body ~= nil then
                local oxy = body.pools.oxy or 0
                if body.health < HALFWAY_CRIT_HEALTH and oxy > 0 then
                    local lift = HALFWAY_CRIT_HEALTH - body.health
                    heal_oxy_chunked(patient, if oxy < lift then oxy else lift)
                end
                if body.properties.deceased ~= nil then
                    sim.body.set_property({ entity = patient, property = "deceased", value = 0 })
                end
            end
            sim.component.set_condition({
                host = patient,
                selector = "heart",
                condition = "arrested",
                held = false,
            })
            play_at("defib_success", user.tile)
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.defib.the_patient_s_heart_restarts", {}),
            })
        end)
        return true
    end)
end

return content
