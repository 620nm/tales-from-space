-- Electrical shock resolution for living bodies: insulation conductivity,
-- immunity tags, chunked burn damage, posture holds, effects, and store drain.
-- Ports tgstation:
--   code/modules/mob/living/living_defense.dm:630-656 (`electrocute_act`),
--   code/modules/mob/living/carbon/human/human_defense.dm:363-379 (`siemens_coeff`),
--   code/modules/mob/living/carbon/carbon_defense.dm:241-291 (stun duration & rules).

local electrocution = {}

export type ShockFlags = {
    tesla: boolean?,
    no_gloves: boolean?,
    ignore_immunity: boolean?,
}

export type ShockOpts = {
    damage: number,
    source: Handle?,
    source_name: string?,
    siemens: number?,
    stun_seconds: number?,
    knockdown_seconds: number?,
    no_stun: boolean?,
    tesla: boolean?,
    no_gloves: boolean?,
    ignore_immunity: boolean?,
    suppress_message: boolean?,
    visual: boolean?,
    sound: boolean?,
}

export type StoreShockOpts = {
    joules: number?,
    damage_per_j: number?,
    max_damage: number?,
    source: Handle?,
    siemens: number?,
    stun_seconds: number?,
    knockdown_seconds: number?,
    no_stun: boolean?,
    tesla: boolean?,
    suppress_message: boolean?,
}

electrocution.TAG_INSULATED = "lunatic/tfs:shock_insulated"
electrocution.TAG_IMMUNE = "lunatic/tfs:shock_immune"
electrocution.TAG_TESLA_IMMUNE = "lunatic/tfs:tesla_shock_immune"

-- Engine `sim.damage.apply` clamps each individual hit claim to 40.0
-- (`docs/luau-api/effects.md`), so larger shocks chunk cleanly.
local MAX_HIT_DAMAGE = 40.0
local MAX_DAMAGE_CHUNKS = 64
local MAX_TOTAL_DAMAGE = MAX_HIT_DAMAGE * MAX_DAMAGE_CHUNKS

-- tg carbon_defense.dm:241 default stun duration (4 s) and energy_ball.dm:346
-- store-shock conversion (`power / 600`, capped at 90).
local DEFAULT_STUN_SECONDS = 4.0
local DEFAULT_DAMAGE_PER_J = 1.0 / 600.0
local DEFAULT_MAX_DAMAGE = 90.0
local JOULES_PER_HP = 20.0
local BROADCAST_RADIUS = 7

local VISUAL_SPARK = "lunatic/tfs:electrocute_spark"
local SOUND_SHOCK = "tesla_shock"

local MSG_VICTIM = "lunatic/tfs:lib.electrocution.victim"
local MSG_SEEN_NAMED = "lunatic/tfs:lib.electrocution.seen_named"
local MSG_SEEN = "lunatic/tfs:lib.electrocution.seen"

-- Non-physical observer/marker body plans that never receive electrical shocks.
local non_shockable_protos: { [string]: boolean } = {
    observer = true,
    room_observer = true,
    landing_beacon = true,
}
local NON_SHOCKABLE_PROTOS = table.freeze(non_shockable_protos)

-- Terminal body thresholds across station body plans.
local dead_thresholds: { [string]: boolean } = {
    dead = true,
    undone = true,
    destroyed = true,
}
local DEAD_THRESHOLDS = table.freeze(dead_thresholds)

-- Body plans declaring `stun` and `knockdown` holds (`content/bodies/human.luau`,
-- `content/bodies/android.luau`). Calling `hold_posture` on other plans raises.
local posture_plans: { [string]: boolean } = {
    human = true,
    android = true,
    android_shell = true,
}
local POSTURE_PLANS = table.freeze(posture_plans)

local defined = false

local function is_finite(value: number): boolean
    return value == value and value < math.huge and value > -math.huge
end

local function tell_bystanders(at: TileAddress, victim: Handle, message: Message): ()
    local witnesses = sim.query.things({
        center = at,
        shape = { circle = { radius = BROADCAST_RADIUS } },
        filter = { placement = "placed", kind = "body" },
    })
    for _, viewer in witnesses.rows do
        if viewer ~= victim then
            sim.message.send({ recipient = viewer, message = message, seen_at = at })
        end
    end
end

local function is_living_shockable_body(entity: Handle): (boolean, BodyRead?)
    if not entity.alive or entity.kind ~= "body" then
        return false, nil
    end
    local proto = entity.prototype
    if proto ~= nil and NON_SHOCKABLE_PROTOS[proto] == true then
        return false, nil
    end
    local body = sim.body.read(entity)
    if body == nil or NON_SHOCKABLE_PROTOS[body.plan] == true then
        return false, nil
    end
    if (body.properties.deceased or 0) >= 0.5 then
        return false, nil
    end
    if body.max_health > 0 and body.health <= -body.max_health then
        return false, nil
    end
    for _, threshold_id in body.thresholds do
        if DEAD_THRESHOLDS[threshold_id] == true then
            return false, nil
        end
    end
    return true, body
end

local function is_slot_insulated(victim: Handle, slot: string): boolean
    local item = sim.seat.contents(victim, slot)[1]
    if item == nil or not item.alive then
        return false
    end
    return sim.tag.has({ entity = item, tag = electrocution.TAG_INSULATED })
end

local function can_hold_posture(victim: Handle, body: BodyRead): boolean
    if POSTURE_PLANS[body.plan] == true then
        return true
    end
    local proto = victim.prototype
    return proto ~= nil and POSTURE_PLANS[proto] == true
end

local function victim_display_name(victim: Handle): string
    local mind = victim.mind
    if mind ~= nil and mind.name ~= "" then
        return mind.name
    end
    return victim.name or victim.prototype or ""
end

local function source_display_name(opts: ShockOpts): string?
    if opts.source_name ~= nil and opts.source_name ~= "" then
        return opts.source_name
    end
    local src = opts.source
    if src ~= nil and src.alive then
        return src.name or src.prototype
    end
    return nil
end

function electrocution.define(): ()
    if defined then
        return
    end
    defined = true
    sim.define("tag", electrocution.TAG_INSULATED, {})
    sim.define("tag", electrocution.TAG_IMMUNE, {})
    sim.define("tag", electrocution.TAG_TESLA_IMMUNE, {})
    sim.define("message", MSG_VICTIM, { placeholders = {} })
    sim.define("message", MSG_SEEN_NAMED, { placeholders = { "victim", "source" } })
    sim.define("message", MSG_SEEN, { placeholders = { "victim" } })
end

function electrocution.is_shockable_mob(entity: Handle): boolean
    local ok = is_living_shockable_body(entity)
    if not ok then
        return false
    end
    return not sim.tag.has({ entity = entity, tag = electrocution.TAG_IMMUNE })
end

-- Effective conductivity multiplier from authoritatively worn equipment
-- (tg human_defense.dm:363-379). Checks `"suit"` and `"gloves"` (safe empty
-- list on plans/packs that do not declare a `"gloves"` seat).
function electrocution.siemens_coeff(victim: Handle, flags: ShockFlags?): number
    if not victim.alive then
        return 0.0
    end
    local tesla = flags ~= nil and flags.tesla == true
    local no_gloves = flags ~= nil and flags.no_gloves == true
    local suit_insulated = is_slot_insulated(victim, "suit")
    local gloves_insulated = is_slot_insulated(victim, "gloves")
    local coeff = 1.0
    if tesla then
        if gloves_insulated then
            coeff -= 0.5
        end
        if suit_insulated then
            coeff -= 0.95
        end
        if coeff < 0.0 then
            coeff = 0.0
        end
        return coeff
    end
    if no_gloves then
        if suit_insulated then
            return 0.0
        end
        return coeff
    end
    if gloves_insulated then
        return 0.0
    end
    if suit_insulated then
        return 0.5
    end
    return coeff
end

-- Deliver an electrical shock to `victim` (tg living_defense.dm:630-656,
-- carbon_defense.dm:241-291). Returns effective burn damage applied.
function electrocution.shock(victim: Handle, opts: ShockOpts): number
    if not is_finite(opts.damage) or opts.damage < 0.0 then
        return 0.0
    end
    local base_siemens = if opts.siemens ~= nil then opts.siemens else 1.0
    if not is_finite(base_siemens) or base_siemens <= 0.0 then
        return 0.0
    end
    local stun_s = if opts.stun_seconds ~= nil then opts.stun_seconds else DEFAULT_STUN_SECONDS
    local knockdown_s = if opts.knockdown_seconds ~= nil then opts.knockdown_seconds else 0.0
    if not is_finite(stun_s) or not is_finite(knockdown_s) then
        return 0.0
    end
    local stun_only = opts.damage == 0.0
        and opts.no_stun ~= true
        and opts.stun_seconds ~= nil
        and stun_s > 0.0
    if opts.damage == 0.0 and not stun_only then
        return 0.0
    end
    local ok, body = is_living_shockable_body(victim)
    if not ok or body == nil then
        return 0.0
    end
    if opts.tesla == true and sim.tag.has({ entity = victim, tag = electrocution.TAG_TESLA_IMMUNE }) then
        return 0.0
    end
    if opts.ignore_immunity ~= true and sim.tag.has({ entity = victim, tag = electrocution.TAG_IMMUNE }) then
        return 0.0
    end
    local eff_siemens = base_siemens * electrocution.siemens_coeff(victim, {
        tesla = opts.tesla,
        no_gloves = opts.no_gloves,
        ignore_immunity = opts.ignore_immunity,
    })
    if not is_finite(eff_siemens) or eff_siemens <= 0.0 then
        return 0.0
    end
    local effective_damage = opts.damage * eff_siemens
    if not is_finite(effective_damage) or effective_damage > MAX_TOTAL_DAMAGE then
        effective_damage = MAX_TOTAL_DAMAGE
    end
    -- tg carbon_defense.dm:264-275: skip stun on `no_stun`, or on Tesla hits
    -- attenuated to `eff_siemens <= 0.5`.
    local should_stun = opts.no_stun ~= true and (opts.tesla ~= true or eff_siemens > 0.5)
    local deals_damage = effective_damage >= 1.0
    local applies_stun = stun_only and should_stun
    if not deals_damage and not applies_stun then
        return 0.0
    end

    local applied_damage = 0.0
    if deals_damage then
        -- `command_fold` sums multiple `damage.apply` calls targeting the same
        -- `(entity, zone)` inside one tick before `deal_damage` clamps at 40.0,
        -- so deliver the first <= 40.0 now and subsequent chunks on following ticks.
        local first_chunk = if effective_damage > MAX_HIT_DAMAGE
            then MAX_HIT_DAMAGE
            else effective_damage
        local first_refused = sim.damage.apply({
            target = victim,
            amounts = { burn = first_chunk },
        })
        if first_refused == nil then
            applied_damage = effective_damage
            local remaining = effective_damage - first_chunk
            if remaining > 0.0 then
                sim.spawn_task(victim, function()
                    local left = remaining
                    local chunks = 1
                    while left > 0.0 and chunks < MAX_DAMAGE_CHUNKS do
                        sim.sleep(1 / sim.tick_hz())
                        local still_ok = is_living_shockable_body(victim)
                        if not still_ok then
                            break
                        end
                        local chunk = if left > MAX_HIT_DAMAGE then MAX_HIT_DAMAGE else left
                        if
                            sim.damage.apply({
                                target = victim,
                                amounts = { burn = chunk },
                            }) ~= nil
                        then
                            break
                        end
                        left -= chunk
                        chunks += 1
                    end
                end)
            end
        elseif not applies_stun then
            return 0.0
        end
    end

    if should_stun and can_hold_posture(victim, body) then
        if stun_s > 0.0 then
            victim:hold_posture("stun", stun_s)
        end
        if knockdown_s > 0.0 then
            victim:hold_posture("knockdown", knockdown_s)
        end
    end

    local at = victim.tile
    if at ~= nil then
        if opts.visual ~= false then
            sim.visual.emit({ effect = VISUAL_SPARK, at = at })
        end
        if opts.sound ~= false then
            sim.sound.play({ sound = SOUND_SHOCK, at = at })
        end
        if opts.suppress_message ~= true then
            sim.message.send({
                recipient = victim,
                message = sim.msg(MSG_VICTIM, {}),
            })
            local who = victim_display_name(victim)
            local src_name = source_display_name(opts)
            local seen_msg = if src_name ~= nil and src_name ~= ""
                then sim.msg(MSG_SEEN_NAMED, { victim = who, source = src_name })
                else sim.msg(MSG_SEEN, { victim = who })
            tell_bystanders(at, victim, seen_msg)
        end
    end

    return applied_damage
end

-- Shock `victim` using stored energy from `store_entity`, draining up to
-- `min(available_j, store.charge_j, applied_hp * 20)` from finite writable
-- stores (`0.0` for unlimited stores or refused writes).
function electrocution.shock_from_store(
    victim: Handle,
    store_entity: Handle,
    opts: StoreShockOpts
): number
    if not store_entity.alive then
        return 0.0
    end
    local store = sim.flow.store(store_entity)
    if store == nil then
        return 0.0
    end
    local damage_per_j = if opts.damage_per_j ~= nil then opts.damage_per_j else DEFAULT_DAMAGE_PER_J
    local max_damage = if opts.max_damage ~= nil then opts.max_damage else DEFAULT_MAX_DAMAGE
    if not is_finite(damage_per_j) or damage_per_j <= 0.0 then
        return 0.0
    end
    if not is_finite(max_damage) or max_damage <= 0.0 then
        return 0.0
    end
    if max_damage > MAX_TOTAL_DAMAGE then
        max_damage = MAX_TOTAL_DAMAGE
    end
    if opts.joules ~= nil and (not is_finite(opts.joules) or opts.joules <= 0.0) then
        return 0.0
    end

    local available_j: number
    local raw_damage: number
    if store.unlimited then
        if opts.joules ~= nil then
            available_j = opts.joules
            raw_damage = available_j * damage_per_j
        else
            local budget_j = max_damage / damage_per_j
            available_j = if is_finite(budget_j) then budget_j else max_damage * JOULES_PER_HP
            raw_damage = max_damage
        end
    else
        local charge_j = store.charge_j
        if not is_finite(charge_j) or charge_j <= 0.0 then
            return 0.0
        end
        available_j = if opts.joules ~= nil and opts.joules < charge_j
            then opts.joules
            else charge_j
        raw_damage = available_j * damage_per_j
    end
    if not is_finite(raw_damage) or raw_damage > max_damage then
        raw_damage = max_damage
    end

    local applied_hp = electrocution.shock(victim, {
        damage = raw_damage,
        source = opts.source or store_entity,
        siemens = opts.siemens,
        stun_seconds = opts.stun_seconds,
        knockdown_seconds = opts.knockdown_seconds,
        no_stun = opts.no_stun,
        tesla = opts.tesla,
        suppress_message = opts.suppress_message,
    })
    if applied_hp <= 0.0 or store.unlimited then
        return 0.0
    end
    local drain_j = applied_hp * JOULES_PER_HP
    if drain_j > available_j then
        drain_j = available_j
    end
    if drain_j > store.charge_j then
        drain_j = store.charge_j
    end
    local next_charge_j = store.charge_j - drain_j
    if next_charge_j < 0.0 then
        next_charge_j = 0.0
    end
    local refused = sim.property.set({
        subject = store_entity,
        values = { ["store.charge_j"] = next_charge_j },
    })
    if refused ~= nil then
        return 0.0
    end
    return drain_j
end

return table.freeze(electrocution)
