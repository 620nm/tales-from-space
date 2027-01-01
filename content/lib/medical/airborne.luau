local breathing = require("@lib/breathing")
local illnesses = require("@lib/medical/illnesses")
local host_illness = require("@lib/medical/host_illness")

local BREATH_INTERVAL_SECONDS = 8
local AIRBORNE_ELAPSED_SECONDS_VAR = "lunatic/tfs:biology.airborne_elapsed_seconds"
local BIO_PROTECTION_VAR = "lunatic/tfs:biology.bio_protection"
local SPREAD_RANGE = 2
local RANGE_QUERY_RADIUS = 3

export type AirborneInventoryRow<T> = {
    read item: T,
    read location: { read kind: string, read equipment_slot: string? },
}

local function inventory_rows(body: Handle): { InventoryItem }
    return sim.inventory(body, { nested = false })
end

local function wears_breath_mask_in(rows: { InventoryItem }): boolean
    for i = 1, #rows do
        local inventory_item = rows[i]
        if inventory_item.location.kind == "worn" then
            local item = inventory_item.item
            if item.prototype == "breath_mask" or item.base == "breath_mask" then
                return true
            end
        end
    end
    return false
end

local function has_breathing_capacity(body: Handle): boolean
    local capacity = sim.capacity(body, "breathing")
    return capacity ~= nil and capacity > 0
end

local function source_is_blocked(masked: boolean, internals_active: boolean): boolean
    return masked or internals_active
end

local function body_source_is_blocked(body: Handle): boolean
    return source_is_blocked(breathing.read_protection(body, wears_breath_mask_in))
end

local function default_bio_reader(item: Handle): unknown
    return sim.field.get(item, BIO_PROTECTION_VAR)
end

local function bio_protection_from_inventory<T>(
    inventory: { read [number]: AirborneInventoryRow<T> },
    read_bio: (T) -> unknown
): number
    local protection = 0
    for i = 1, #inventory do
        local inventory_item = inventory[i]
        local location = inventory_item.location
        if location.kind == "worn"
            and (location.equipment_slot == "headwear" or location.equipment_slot == "mask")
        then
            local item_protection = read_bio(inventory_item.item)
            if type(item_protection) == "number" then
                protection += item_protection
            end
        end
    end
    return if protection < 0 then 0 elseif protection > 100 then 100 else protection
end

local function bio_protection_in(rows: { InventoryItem }): number
    return bio_protection_from_inventory(rows, default_bio_reader)
end

local function bio_protection(body: Handle): number
    return bio_protection_in(inventory_rows(body))
end

type ProtectionStage = "internals" | "bio"
type ProtectionRoll = (ProtectionStage) -> number

local function protection_allows_catch(
    bio_points: number,
    internals_active: boolean,
    roll: ProtectionRoll
): boolean
    if internals_active and roll("internals") < 0.75 then
        return false
    end
    local clamped_bio = if bio_points < 0 then 0 elseif bio_points > 100 then 100 else bio_points
    local bio_probability = clamped_bio / 100
    if bio_probability > 0 and roll("bio") < bio_probability then
        return false
    end
    return true
end

local function has_working_lungs(
    body: Handle,
    life_sockets: host_illness.SocketMap?,
    sockets_read: boolean?
): boolean
    local sockets = if sockets_read == true then life_sockets else sim.sockets(body)
    if sockets == nil then
        return false
    end
    local lungs = sockets.lungs
    return lungs ~= nil and lungs.ok == true
end

local function within_spread_range(source_tile: TileAddress, target: TileAddress?): boolean
    if target == nil then
        return false
    end
    if target.instance ~= source_tile.instance or target.z ~= source_tile.z then
        return false
    end
    local dx = source_tile.absolute_x - target.absolute_x
    if dx < 0 then
        dx = -dx
    end
    local dy = source_tile.absolute_y - target.absolute_y
    if dy < 0 then
        dy = -dy
    end
    return dx <= SPREAD_RANGE and dy <= SPREAD_RANGE
end

local airborne = {}
airborne.bio_protection = bio_protection
airborne.bio_protection_from_inventory = bio_protection_from_inventory
airborne.protection_allows_catch = protection_allows_catch
airborne.source_is_blocked = source_is_blocked
airborne.body_source_is_blocked = body_source_is_blocked
airborne.uses_internals = breathing.is_using_internals

-- tg: code/datums/diseases/cold.dm:1-12 and code/datums/diseases/_disease.dm:24-60,300-335,419-423.
-- tg: code/datums/diseases/_MobProcs.dm:102-109,136-186 and code/__DEFINES/maths.dm:244-247.
-- The 8 s cadence follows code/modules/mob/living/carbon/life.dm:46-57.
-- Range plus the native gas crossing approximates shared air; it does not model atmos or FOV.
function airborne.on_life(
    ev: MobLifePayload,
    life_fields: { [string]: any }?,
    body_facts: BodyRead?,
    life_sockets: host_illness.SocketMap?,
    sockets_read: boolean?
): ()
    local source = ev.entity
    if not source.alive then
        return
    end
    if host_illness.is_empty_life_batch(life_fields) then
        return
    end
    local infections = host_illness.snapshot_for_life(source, life_fields)
    if #infections == 0 then
        return
    end

    local previous_elapsed = if life_fields ~= nil
        then life_fields[AIRBORNE_ELAPSED_SECONDS_VAR]
        else sim.field.get(source, AIRBORNE_ELAPSED_SECONDS_VAR)
    local elapsed_seconds = if type(previous_elapsed) == "number" then previous_elapsed else 0
    local accumulated_seconds = elapsed_seconds + ev.elapsed_seconds
    local breaths_due = accumulated_seconds // BREATH_INTERVAL_SECONDS
    sim.field.set({
        entity = source,
        key = AIRBORNE_ELAPSED_SECONDS_VAR,
        value = accumulated_seconds - breaths_due * BREATH_INTERVAL_SECONDS,
    })
    if breaths_due == 0 then
        return
    end

    local source_facts = if body_facts ~= nil then body_facts else sim.body.read(source)
    if source_facts == nil or source_facts.animate ~= true then
        return
    end
    if not has_working_lungs(source, life_sockets, sockets_read)
        or not has_breathing_capacity(source)
        or body_source_is_blocked(source)
    then
        return
    end

    -- A live unplaced body has no tile.
    local source_tile = source.tile
    if source_tile == nil then
        return
    end

    -- All breaths share this occurrence's gas paths. Skip the search entirely
    -- when no infection emits.
    local nearby: ThingPage? = nil
    for _ = 1, breaths_due do
        for _, infection in infections do
            local definition = illnesses.get(infection.index)
            if definition ~= nil then
                local miss = 1 - (definition.infectivity * 4) / 100
                local breath_probability = 1 - miss * miss
                local def_id = definition.id
                local source_purpose = "medical.airborne.source." .. def_id
                if sim.random_for(source_purpose, source) < breath_probability then
                    local raw_exposure = 50 * definition.spreading_modifier - 1
                    local exposure_probability = (if raw_exposure < 50 then raw_exposure else 50) / 100
                    local target_purpose = "medical.airborne.target." .. def_id
                    local internals_purpose = "medical.airborne.target.internals." .. def_id
                    local bio_purpose = "medical.airborne.target.bio." .. def_id
                    local exposure_indices = { infection.index }

                    local page = nearby or sim.query.things({
                        center = source_tile,
                        shape = { circle = { radius = RANGE_QUERY_RADIUS } },
                        filter = { placement = "placed", kind = "body", reachable = "gas" },
                    })
                    if page.cut_short or page.next_cursor ~= nil then
                        return
                    end
                    nearby = page
                    for _, candidate in page.rows do
                        if candidate ~= source and candidate.alive then
                            local target_facts = sim.body.read(candidate)
                            if target_facts ~= nil
                                and target_facts.animate == true
                                and has_breathing_capacity(candidate)
                            then
                                local target_tile = candidate.tile
                                if within_spread_range(source_tile, target_tile) then
                                    local bio, supplied = breathing.read_protection(candidate, bio_protection_in)
                                    local protection_passes = protection_allows_catch(
                                        bio,
                                        supplied,
                                        function(stage: ProtectionStage): number
                                            return sim.random_for(
                                                if stage == "internals"
                                                    then internals_purpose
                                                    else bio_purpose,
                                                candidate
                                            )
                                        end
                                    )
                                    if protection_passes
                                        and sim.random_for(target_purpose, candidate) < exposure_probability
                                    then
                                        host_illness.expose(candidate, exposure_indices, "airborne")
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

return airborne
