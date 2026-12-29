local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local research_awards = require("@lib/research/awards")
local surgery = require("@lib/medical/surgery")
local surgery_execution = require("@lib/medical/surgery_execution")
local surgery_tools = require("@lib/medical/surgery_tools")

-- The defibrillator: restarts an arrested heart (`carbon.dm:784-835`,
-- `defib.dm:564-681`). Death latches `deceased` and holds `arrested` on
-- the heart without ruining it, so `organ.failing` stays a genuine
-- `DEFIB_FAIL_FAILING_HEART` refusal. Living patients carrying a seated
-- `arrested` heart may also be shocked to restart it. Clicking an open,
-- sawed dead head delegates to `shock_brain` / `reboot_brain` in
-- `@lib/medical/surgery`.
--
-- NOT PORTED: back-worn unit, detachable wielded paddles, cell, safety,
-- and cooldown.
local MAX_REVIVE_BRUTE_DAMAGE = 180
local MAX_REVIVE_FIRE_DAMAGE = 180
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

local function has_condition(list: { string }, needle: string): boolean
    for _, cond in list do
        if cond == needle then
            return true
        end
    end
    return false
end

local function play_at(sound: string, at: TileAddress?): ()
    if at ~= nil then
        sim.sound.play({ sound = sound, at = at })
    end
end

local function heal_oxy_chunked(patient: Handle, total: number): boolean
    local left = total
    local yielded = false
    while left > 1e-6 do
        local chunk = if left < MAX_HEAL_CHUNK then left else MAX_HEAL_CHUNK
        sim.healing.apply({ target = patient, amounts = { oxy = chunk } })
        left -= chunk
        if left > 1e-6 then
            sim.sleep(1 / sim.tick_hz())
            yielded = true
            if patient.alive ~= true then
                return yielded
            end
        end
    end
    return yielded
end

local function still_holding(user: Handle, patient: Handle, implement: Handle): boolean
    return user.alive == true
        and patient.alive == true
        and implement.alive == true
        and surgery_tools.active_held(user) == implement
        and user.tile ~= nil
end

-- tg's `can_defib` (`carbon.dm:784-835`, `defib.dm:673-681`): returns nil when shockable.
local function refusal(patient: Handle, body: BodyRead?): Message?
    if patient.alive ~= true then
        return sim.msg("lunatic/tfs:items.defib.cannot_defib", {})
    end
    if body == nil then
        return sim.msg("lunatic/tfs:items.defib.cannot_defib", {})
    end
    local sockets = sim.sockets(patient)
    local heart_sock = if sockets ~= nil then sockets.heart else nil
    if body.animate then
        local living_arrest = heart_sock ~= nil
            and heart_sock.seated ~= false
            and has_condition(heart_sock.conditions, "arrested")
        if not living_arrest then
            return sim.msg("lunatic/tfs:items.defib.beating", {})
        end
        if surgery_tools.is_chest_thick_covered(patient) then
            return sim.msg("lunatic/tfs:items.defib.chest_blocked", {})
        end
        if heart_sock == nil or heart_sock.seated == false then
            return sim.msg("lunatic/tfs:items.defib.no_heart", {})
        end
        local heart = sim.organ(heart_sock.seated)
        if heart == nil or heart.failing then
            return sim.msg("lunatic/tfs:items.defib.heart_failing", {})
        end
        return nil
    end
    if surgery_tools.is_chest_thick_covered(patient) then
        return sim.msg("lunatic/tfs:items.defib.chest_blocked", {})
    end
    local brute = body.pools.brute or 0
    local burn = body.pools.burn or 0
    -- The shock lifts only oxygen loss, so the rest must leave the body above
    -- its death line. `health` weighs limbs by `coeff`; the raw pools do not.
    local health_without_oxy = body.health + (body.pools.oxy or 0)
    if
        brute >= MAX_REVIVE_BRUTE_DAMAGE
        or burn >= MAX_REVIVE_FIRE_DAMAGE
        or health_without_oxy <= -body.max_health
    then
        return sim.msg("lunatic/tfs:items.defib.too_severe", {})
    end
    if body.fluid ~= nil and body.fluid <= BLOOD_DEAD_BELOW then
        return sim.msg("lunatic/tfs:items.defib.no_blood", {})
    end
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

local function fail_slip(user: Handle): ()
    play_at("defib_failed", user.tile)
    sim.message.send({
        recipient = user,
        message = sim.msg("lunatic/tfs:items.defib.the_paddles_slip", {}),
    })
end

local function run_shock(user: Handle, patient: Handle, implement: Handle): ()
    local opts: DoAfterOptions = { subject = patient, stationary = true, subject_stationary = true }
    if sim.do_after(user, CHARGE_PHASE_ONE_S, opts) ~= "ok" then
        fail_slip(user)
        return
    end
    if not still_holding(user, patient, implement) then
        fail_slip(user)
        return
    end
    play_at("defib_charge", user.tile)
    if sim.do_after(user, CHARGE_PHASE_TWO_S, opts) ~= "ok" then
        fail_slip(user)
        return
    end
    if not still_holding(user, patient, implement) then
        fail_slip(user)
        return
    end
    local body = sim.body.read(patient)
    local still = refusal(patient, body)
    if still ~= nil then
        play_at("defib_failed", user.tile)
        sim.message.send({ recipient = user, message = still })
        return
    end
    play_at("defib_zap", user.tile)
    if body ~= nil and not body.animate then
        local oxy = body.pools.oxy or 0
        if body.health < HALFWAY_CRIT_HEALTH and oxy > 0 then
            local lift = HALFWAY_CRIT_HEALTH - body.health
            local healing = if oxy < lift then oxy else lift
            local yielded = heal_oxy_chunked(patient, healing)
            if patient.alive ~= true then
                return
            end
            if yielded then
                body = sim.body.read(patient)
            end
        end
        if body ~= nil and body.properties.deceased ~= nil then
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
    research_awards.grant("med_defib", {
        actor = user,
        site = patient.tile or user.tile,
        target_key = tostring(patient),
    })
end

local function on_attack_swing(ev: AttackSwingPayload): boolean | { replaced: boolean }
    local user, patient = ev.actor, ev.target
    local implement = ev.implement
    if implement == nil then
        return { replaced = false }
    end
    local body = sim.body.read(patient)
    if body == nil then
        return { replaced = false }
    end
    if implement ~= user and surgery.on_attack_swing(user, patient, implement) then
        return true
    end
    if surgery_execution.is_busy(user) then
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:lib.surgery.already_operating", {}),
        })
        return true
    end
    local why = refusal(patient, body)
    if why ~= nil then
        play_at("defib_failed", ev.at)
        sim.message.send({ recipient = user, message = why })
        return true
    end
    sim.message.send({
        recipient = user,
        message = sim.msg("lunatic/tfs:items.defib.you_charge_the_defibrillator", {}),
    })
    local serial = surgery_execution.claim_busy(user, CHARGE_PHASE_ONE_S + CHARGE_PHASE_TWO_S)
    sim.spawn_task(user, function()
        run_shock(user, patient, implement)
        surgery_execution.release_busy(user, serial)
    end)
    return true
end

content.actions = { action_rules.attack("defibrillate") }

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    script_definition:handle("attack.swing", { kind = "replace", route = "attack" }, on_attack_swing)
end

return content
