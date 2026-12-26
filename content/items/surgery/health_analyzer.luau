local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local blood_identity = require("@lib/blood_identity")
local analyzer_pathogens = require("@lib/medical/analyzer_pathogens")

-- One liter of the pack's blood is 2.5 mol (substances/blood.luau:6-12; 0.025 mol/cl).
local BLOOD_MOLES_PER_L = 2.5
-- tg SAFE/OKAY thresholds: code/__DEFINES/mobs.dm:20-22, health_analyzer.dm:376-400.
local LOW_BLOOD_FRACTION = 0.85
local CRITICAL_BLOOD_FRACTION = 0.70

type MessageArgs = { [string]: string | number | boolean | Quantity }

local function send_line(user: Handle, suffix: string, args: MessageArgs): ()
    sim.message.send({
        recipient = user,
        message = sim.msg("lunatic/tfs:items.health_analyzer." .. suffix, args),
    })
end

local function play_scan_sound(user: Handle): ()
    local at = user.tile
    if at ~= nil then
        sim.sound.play({ sound = "health_analyzer_scan", at = at })
    end
end

-- tg rounds displayed health/blood percentages half-up before formatting.
local function rounded(value: number): number
    return (value + 0.5) // 1
end

local function sorted_keys<V>(map: { [string]: V }): { string }
    local keys: { string } = {}
    for key in map do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local function has_condition(conditions: { string }, wanted: string): boolean
    for _, cond in conditions do
        if cond == wanted then
            return true
        end
    end
    return false
end

local function report_abnormalities(user: Handle, target: Handle, state: BodyRead): ()
    local temp_k = state.properties.core_temperature_k
    if temp_k ~= nil and (temp_k < 306.0 or temp_k > 314.0) then
        send_line(user, "core_temp", {
            temp = sim.qty(temp_k, "k", { decimals = 1 }),
        })
    end

    local parts = sim.parts(target)
    if parts ~= nil then
        local missing: { string } = {}
        for _, zone in sorted_keys(parts) do
            local part = parts[zone]
            if not part.present then
                missing[#missing + 1] = part.label
            end
        end
        if #missing > 0 then
            send_line(user, "missing_limbs", {
                limbs = table.concat(missing, ", "),
            })
        end
    end

    local sockets = sim.sockets(target)
    if sockets == nil then
        return
    end
    for _, id in sorted_keys(sockets) do
        local sock = sockets[id]
        local organ_label = sock.name or id
        if sock.seated == false then
            send_line(user, "organ_missing", { organ = organ_label })
        else
            local organ = sim.organ(sock.seated)
            if organ ~= nil and organ.failing then
                send_line(user, "organ_failing", { organ = organ_label })
            elseif id == "heart" and has_condition(sock.conditions, "arrested") then
                send_line(user, "heart_arrested", {})
            elseif
                sock.damage ~= nil
                and sock.max ~= nil
                and sock.max > 0
                and (not sock.ok or sock.damage >= sock.max * 0.25)
            then
                send_line(user, "organ_damaged", {
                    organ = organ_label,
                    percent = sim.qty(rounded(sock.damage / sock.max * 100), "percent", {
                        precision = "integer",
                    }),
                })
            end
        end
    end
end

local function subject_name(target: Handle): string
    return target.name or target.prototype or target.base or "?"
end

local function type_name(type_index: number?): string?
    if type_index == nil then
        return nil
    end
    return blood_identity.NAMES[type_index + 1]
end

local function compatible_donor_names(receiver: number): string
    local names: { string } = {}
    for _, donor in blood_identity.donors_for(receiver) do
        local name = blood_identity.NAMES[donor + 1]
        if name ~= nil then
            names[#names + 1] = name
        end
    end
    return table.concat(names, ", ")
end

local function report_body(user: Handle, target: Handle, state: BodyRead): ()
    send_line(user, "results", { subject = subject_name(target) })

    local animate: boolean? = state.animate
    if animate ~= true then
        send_line(user, "status_deceased", {})
    else
        local health: number? = state.health
        local max_health: number? = state.max_health
        if health ~= nil and max_health ~= nil and max_health > 0 then
            send_line(user, "status_healthy", {
                percent = sim.qty(rounded(health / max_health * 100), "percent", { precision = "integer" }),
            })
        end
    end

    -- tg: code/game/objects/items/devices/scanners/health_analyzer.dm:151-163 and :230-245.
    local brute: number? = state.pools.brute
    local burn: number? = state.pools.burn
    local tox: number? = state.pools.tox
    local oxy: number? = state.pools.oxy
    send_line(user, "damage", {
        brute = sim.num(math.ceil(brute or 0), { integer = true }),
        burn = sim.num(math.ceil(burn or 0), { integer = true }),
        tox = sim.num(math.ceil(tox or 0), { integer = true }),
        oxy = sim.num(math.ceil(oxy or 0), { integer = true }),
    })

    local blood: number? = state.fluid
    local normal: number? = state.fluid_normal
    if blood == nil or normal == nil or normal <= 0 then
        return
    end

    local fraction = blood / normal
    local percent = sim.qty(rounded(fraction * 100), "percent", { precision = "integer" })
    local volume = sim.qty(blood / BLOOD_MOLES_PER_L, "l")
    local band = "normal"
    if fraction <= CRITICAL_BLOOD_FRACTION then
        band = "critical"
    elseif fraction <= LOW_BLOOD_FRACTION then
        band = "low"
    end

    local blood_type = blood_identity.type_of(target)
    local name = type_name(blood_type)
    if name == nil then
        send_line(user, "blood_" .. band .. "_untyped", {
            percent = percent,
            volume = volume,
        })
    else
        send_line(user, "blood_" .. band .. "_typed", {
            percent = percent,
            volume = volume,
            type = name,
        })
        send_line(user, "compatible_donors", {
            types = compatible_donor_names(blood_type :: number),
        })
    end

    if band == "low" then
        send_line(user, "recommend_low", {})
    elseif band == "critical" then
        send_line(user, "recommend_critical", {})
    end

    report_abnormalities(user, target, state)
end

local function report_vessel(user: Handle, target: Handle, read: MatterRead): ()
    send_line(user, "results", { subject = subject_name(target) })

    local blood = read.contents.blood
    local moles = 0
    if blood ~= nil then
        moles = (blood.solid or 0) + (blood.liquid or 0) + (blood.gas or 0) + (blood.suspended or 0)
    end
    local volume = sim.qty(moles / BLOOD_MOLES_PER_L, "l")
    local name = type_name(blood_identity.type_of(target))
    if name == nil then
        send_line(user, "vessel_untyped", { volume = volume })
    else
        send_line(user, "vessel_typed", { volume = volume, type = name })
    end

    analyzer_pathogens.report(user, target, "vessel")
end

local function in_body_reach(user: Handle, target: Handle): boolean
    -- Matches syringe reach and rejects other instances, planes, and obstructed sight.
    local from, to = user.tile, target.tile
    return from ~= nil
        and to ~= nil
        and from.instance == to.instance
        and from.z == to.z
        and math.abs(from.x - to.x) <= 1
        and math.abs(from.y - to.y) <= 1
        and sim.query.crossing(user, target, "sight") == true
end

local vessel_selector: action_rules.Selector = {
    all = {
        action_rules.kind("item"),
        action_rules.fact("target.has_matter", true),
    },
}
local vessel_action = action_rules.primary("scan_vessel", vessel_selector)

local self_action: action_rules.Action = {
    id = "scan_self",
    gesture = "self",
    route = "self_use",
    label = "lunatic/tfs:ui.affordance.scan_self",
    target = true,
}

local content = {
    id = "health_analyzer",
    category = "medical/devices",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.health_analyzer.name",
    name = "health analyzer",
    sprite = "health_analyzer",
    inhand_sprite = { "held_health_analyzer_l", "held_health_analyzer_r" },
    acts_on_items = true,
    actions = {
        action_rules.attack("scan_body"),
        self_action,
        vessel_action,
    },
}

if sim ~= nil then
    local definition = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    local function on_attack_swing(
        ev: AttackSwingPayload
    ): boolean | { replaced: boolean }
        local user, target = ev.actor, ev.target
        if target == nil then
            return { replaced = false }
        end
        local state = sim.body.read(target)
        if state == nil then
            return { replaced = false }
        end
        if not in_body_reach(user, target) then
            send_line(user, "out_of_reach", {})
            return true
        end
        report_body(user, target, state)
        analyzer_pathogens.report(user, target, "body")
        play_scan_sound(user)
        return true
    end

    local function on_self_use(
        ev: InteractionUsePayload
    ): boolean | { replaced: boolean }
        local user = ev.actor
        local state = sim.body.read(user)
        if state == nil then
            return { replaced = false }
        end
        report_body(user, user, state)
        analyzer_pathogens.report(user, user, "body")
        play_scan_sound(user)
        return true
    end

    local function on_item_use(
        ev: InteractionUsePayload
    ): boolean | { replaced: boolean }
        local user = ev.actor
        local claim = ev.claim
        local target = claim and claim.entity or nil
        if target == nil then
            return { replaced = false }
        end
        local read = sim.matter_read(target)
        if read == nil then
            return { replaced = false }
        end
        report_vessel(user, target, read)
        play_scan_sound(user)
        return true
    end

    definition:handle("attack.swing", { kind = "replace", route = "attack" }, on_attack_swing)
    definition:handle("interaction.use", { kind = "replace", route = "self" }, on_self_use)
    definition:handle("interaction.use", { kind = "replace", route = "use" }, on_item_use)
end

return content
