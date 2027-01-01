-- Thrown, shrapnel, and physical-contact impact policy (tg
-- `code/modules/mob/living/living_defense.dm:263-280`,
-- `code/modules/mob/mob_helpers.dm:66-72`).
local impact = {}

-- tg `get_random_valid_zone` uses 65% for thrown hits
-- (`code/modules/mob/living/living_defense.dm:263-264`).
local THROWN_AIM_CHANCE = 65
local SHRAPNEL_LEAK_STACKS = 1.0
local SHRAPNEL_ORGAN_CHANCE = 0.70
local SHRAPNEL_ORGAN_WEAR_SCALE = 0.5
local DEFAULT_ZONE = "chest"
local PART_WEIGHTS: { [string]: number } = {
    head = 1,
    chest = 1,
}

local hit_seq = 0

local function next_hit_key(target: Handle, at: TileAddress): string
    hit_seq += 1
    local raw = tostring(target)
        .. "_"
        .. at.x
        .. "_"
        .. at.y
        .. "_"
        .. at.z
        .. "_"
        .. sim.tick()
        .. "_"
        .. hit_seq
    local tail = raw:lower():gsub("[^a-z0-9_./-]", "_"):sub(1, 100)
    return "lunatic/tfs:impact/" .. tail
end

local function pick_blood_zone(target: Handle, key: string): string?
    local parts = sim.parts(target)
    if parts == nil then
        return nil
    end
    local present: { string } = {}
    local has_default = false
    for zone, part in parts do
        if part.present then
            present[#present + 1] = zone
            if zone == DEFAULT_ZONE then
                has_default = true
            end
        end
    end
    if #present == 0 then
        return nil
    end
    table.sort(present)
    if
        has_default
        and sim.random_keyed("impact.shrapnel.zone_default", key) * 100 < THROWN_AIM_CHANCE
    then
        return DEFAULT_ZONE
    end
    local total = 0
    for _, zone in present do
        total += PART_WEIGHTS[zone] or 4
    end
    local roll = sim.random_keyed("impact.shrapnel.zone_pick", key) * total
    local acc = 0
    for _, zone in present do
        acc += PART_WEIGHTS[zone] or 4
        if roll < acc then
            return zone
        end
    end
    return present[#present]
end

local function wear_random_organ(target: Handle, amount: number, key: string): ()
    local sockets = sim.sockets(target)
    if sockets == nil then
        return
    end
    local seated: { string } = {}
    for id, row in sockets do
        if row.seated ~= false then
            seated[#seated + 1] = id
        end
    end
    if #seated == 0 then
        return
    end
    if sim.random_keyed("impact.shrapnel.organ_chance", key) >= SHRAPNEL_ORGAN_CHANCE then
        return
    end
    table.sort(seated)
    local count = #seated
    local raw_index = (sim.random_keyed("impact.shrapnel.organ_pick", key) * count) // 1 + 1
    local index = if raw_index < count then raw_index else count
    sim.component.wear({
        host = target,
        selector = seated[index],
        amount = amount * SHRAPNEL_ORGAN_WEAR_SCALE,
    })
end

local function visible_at_impact(at: TileAddress, viewer: Handle): { Handle }
    return sim.query.things({
        center = at,
        shape = { circle = { radius = 0 } },
        filter = { placement = "placed", visible_to = viewer },
    }).rows
end

local function visible_throw_name(implement: Handle?, visible: { Handle }): string
    if implement ~= nil and table.find(visible, implement) ~= nil then
        return implement.name or "something"
    end
    return "something"
end

local function handle_throw(ev: AttackHitPayload): ()
    local target = ev.target
    if target.alive ~= true or sim.body.read(target) == nil then
        return
    end
    if ev.amount > 0 then
        sim.damage.apply({
            target = target,
            amounts = { brute = ev.amount },
            aim_chance = THROWN_AIM_CHANCE,
        })
    end
    local implement = ev.implement
    local visible_to_target = visible_at_impact(ev.at, target)
    -- tg reports a thrown hit even when force is zero (`living_defense.dm:278-280`).
    sim.message.send({
        recipient = target,
        message = sim.msg("lunatic/tfs:lib.thrown_hit.victim", {
            thing = visible_throw_name(implement, visible_to_target),
        }),
    })
    local thrower = ev.actor
    if thrower == nil or thrower.alive ~= true or thrower == target then
        return
    end
    local visible_to_thrower = visible_at_impact(ev.at, thrower)
    if table.find(visible_to_thrower, target) == nil then
        return
    end
    sim.message.send({
        recipient = thrower,
        message = sim.msg("lunatic/tfs:lib.thrown_hit.thrower", {
            thing = visible_throw_name(implement, visible_to_thrower),
            target = target.name or "someone",
        }),
        seen_at = ev.at,
    })
end

local function handle_shrapnel(ev: AttackHitPayload): ()
    if ev.implement ~= nil then
        sim.entity.despawn({ entity = ev.implement })
    end
    local target = ev.target
    if target.alive ~= true then
        return
    end
    local body = sim.body.read(target)
    if body == nil then
        return
    end
    if ev.amount > 0 then
        sim.damage.apply({
            target = target,
            amounts = { brute = ev.amount },
            aim_chance = THROWN_AIM_CHANCE,
        })
    end
    local key = next_hit_key(target, ev.at)
    if body.fluid ~= nil then
        local zone = pick_blood_zone(target, key)
        if zone ~= nil then
            sim.body.leak({
                entity = target,
                zone = zone,
                reservoir = "blood",
                stacks = SHRAPNEL_LEAK_STACKS,
            })
        end
    end
    if ev.amount > 0 then
        wear_random_organ(target, ev.amount, key)
    end
end

function impact.on_attack_hit(ev: AttackHitPayload): { replaced: boolean }
    if ev.canceled then
        return { replaced = false }
    end
    if ev.source == "throw" then
        if ev.implement ~= nil and ev.implement.prototype == "shrapnel" then
            handle_shrapnel(ev)
        else
            handle_throw(ev)
        end
        return { replaced = true }
    end
    return { replaced = false }
end

function impact.on_contact_done(ev: MotionContactDonePayload): ()
    local target = ev.target
    if
        target == nil
        or target.alive ~= true
        or ev.energy <= 0
        or ev.result ~= "done"
        or sim.body.read(target) == nil
    then
        return
    end
    sim.damage.apply({
        target = target,
        amounts = { brute = ev.energy },
    })
end

return impact
