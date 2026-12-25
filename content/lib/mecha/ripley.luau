-- APLU MK-I "Ripley" behavior wiring over the generic piloting library.
-- Pinned tgstation 5ee81d694bd1f15bb4f39e3da49918ead35de4ca:
--   code/modules/vehicles/mecha/working/ripley.dm:25-26,290
--   code/modules/vehicles/mecha/mecha_mob_interaction.dm:37-40,219-227
--   code/modules/vehicles/mecha/mecha_defense.dm:571-580
--   code/modules/vehicles/mecha/_mecha.dm:154.
local piloting = require("@lib/remote/piloting")

local ripley = {}

local COCKPIT_SEAT = "cockpit"
local EQUIPMENT_SEAT = "equipment"
local CARGO_SEAT = "cargo"
local CARGO_CAPACITY = 15 -- working/ripley.dm:290
local ENTER_DELAY = 1.0 -- working/ripley.dm:25 (enter_delay = 10 deciseconds)
local EXIT_DELAY = 1.0 -- working/ripley.dm:26 (exit_delay = 10 deciseconds)
local PRY_DELAY = 2.0 -- pack-tuned forced-removal wait (no tgstation equivalent)
local DESTRUCTION_KNOCKDOWN_SECONDS = 2.0 -- _mecha.dm:154 (destruction_sleep_duration = 2 SECONDS)
local CLAMP_PROTOTYPE = "mecha_hydraulic_clamp"
local WRECKAGE_PROTOTYPE = "ripley_wreckage"
local CLAMP_TOKEN_PREFIX = "ripley_clamp:"
local CLAMP_SPAWNED_FIELD = "lunatic/tfs:ripley_clamp_spawned"
local CANOPY_INIT_FIELD = "lunatic/tfs:ripley_canopy_init"
local DESTROYED_FIELD = "lunatic/tfs:ripley_destroyed"
local RIPLEY_TAG = "lunatic/tfs:ripley_exosuit"

local CARGO_DROP_OFFSETS: { { read x: number, read y: number } } = table.freeze({
    table.freeze({ x = 0, y = 0 }),
    table.freeze({ x = 1, y = 0 }),
    table.freeze({ x = -1, y = 0 }),
    table.freeze({ x = 0, y = -1 }),
    table.freeze({ x = 0, y = 1 }),
    table.freeze({ x = 1, y = -1 }),
    table.freeze({ x = -1, y = -1 }),
    table.freeze({ x = 1, y = 1 }),
    table.freeze({ x = -1, y = 1 }),
    table.freeze({ x = 0, y = -2 }),
    table.freeze({ x = 1, y = -2 }),
    table.freeze({ x = -1, y = -2 }),
    table.freeze({ x = 2, y = -2 }),
    table.freeze({ x = -2, y = -2 }),
    table.freeze({ x = 2, y = -1 }),
    table.freeze({ x = 2, y = 0 }),
    table.freeze({ x = 2, y = 1 }),
    table.freeze({ x = 2, y = 2 }),
    table.freeze({ x = 1, y = 2 }),
    table.freeze({ x = 0, y = 2 }),
    table.freeze({ x = -1, y = 2 }),
    table.freeze({ x = -2, y = 2 }),
    table.freeze({ x = -2, y = 1 }),
    table.freeze({ x = -2, y = 0 }),
    table.freeze({ x = -2, y = -1 }),
})

type PendingUnload = {
    item: EntityRef,
    vehicle: EntityRef,
    vehicle_key: string,
    origin: TileAddress,
    next_offset: number,
    refresh: boolean,
}

type PendingDespawn = {
    ref: EntityRef,
    waiting_pilot: boolean,
}

local next_unload_seq = 1
local pending_clamps: { [string]: EntityRef } = {}
local clamp_spawning: { [string]: boolean } = {}
local pending_unloads: { [number]: PendingUnload } = {}
local pending_drop_counts: { [string]: number } = {}
local pending_despawns: { [string]: PendingDespawn } = {}

local function set_canopy(vehicle: Handle, occupied: boolean): ()
    if not vehicle.alive then
        return
    end
    if occupied then
        sim.appearance.set_state({ entity = vehicle })
    else
        sim.appearance.set_state({ entity = vehicle, state = "open" })
    end
end

local function tile_for_cargo_offset(origin: TileAddress, offset_index: number): TileAddress?
    local off = CARGO_DROP_OFFSETS[offset_index]
    if off == nil then
        return nil
    end
    if offset_index == 1 then
        return origin
    end
    return sim.map_tile(origin, origin.x + off.x, origin.y + off.y, origin.z)
end

local function queue_cargo_drop(
    item: Handle,
    vehicle: Handle,
    origin: TileAddress,
    start_offset: number,
    refresh: boolean
): boolean
    local first = start_offset
    if first == 1 and vehicle.alive then
        local vt = vehicle.tile
        if vt ~= nil and vt.x == origin.x and vt.y == origin.y and vt.z == origin.z then
            first = 2
        end
    end
    for idx = first, #CARGO_DROP_OFFSETS do
        local candidate = tile_for_cargo_offset(origin, idx)
        if candidate ~= nil then
            local seq = next_unload_seq
            next_unload_seq += 1
            pending_unloads[seq] = {
                item = item:ref(),
                vehicle = vehicle:ref(),
                vehicle_key = tostring(vehicle),
                origin = origin,
                next_offset = idx + 1,
                refresh = refresh,
            }
            sim.entity.transfer({
                entity = item,
                to = candidate,
                reason = "unload",
                token = { kind = "ripley_unload", seq = seq },
            })
            return true
        end
    end
    return false
end

local function inc_drop_count(key: string): ()
    pending_drop_counts[key] = (pending_drop_counts[key] or 0) + 1
end

local function dec_drop_count(key: string): ()
    local n = pending_drop_counts[key]
    if n == nil then
        return
    end
    if n <= 1 then
        pending_drop_counts[key] = nil
    else
        pending_drop_counts[key] = n - 1
    end
end

local function maybe_despawn_destroyed(vehicle: Handle): ()
    if not vehicle.alive then
        return
    end
    local key = tostring(vehicle)
    local pending = pending_despawns[key]
    if pending == nil then
        return
    end
    if pending.waiting_pilot or pending_drop_counts[key] ~= nil then
        return
    end
    pending_despawns[key] = nil
    piloting.cleanup_vehicle(vehicle)
    sim.entity.despawn({ entity = vehicle, contents = "release" })
end

local function drop_cargo(vehicle: Handle, origin: TileAddress): ()
    local key = tostring(vehicle)
    local items = sim.seat.contents(vehicle, CARGO_SEAT)
    for i = 1, #items do
        local item = items[i]
        if item ~= nil and item.alive then
            if queue_cargo_drop(item, vehicle, origin, 1, false) then
                inc_drop_count(key)
            end
        end
    end
end

local function on_unload(_actor: Handle, vehicle: Handle, index: number): ()
    if piloting.is_exiting(vehicle) then
        return
    end
    local origin = vehicle.tile
    if origin == nil then
        return
    end
    local items = sim.seat.contents(vehicle, CARGO_SEAT)
    local item = items[index]
    if item == nil or not item.alive then
        return
    end
    if queue_cargo_drop(item, vehicle, origin, 1, true) then
        inc_drop_count(tostring(vehicle))
    end
end

local function on_transfer_done(ev: EntityTransferDonePayload): ()
    local tok = ev.token
    if type(tok) ~= "table" or tok.kind ~= "ripley_unload" then
        return
    end
    local seq = tok.seq
    if type(seq) ~= "number" then
        return
    end
    local entry = pending_unloads[seq]
    pending_unloads[seq] = nil
    if entry == nil then
        return
    end
    local vehicle = sim.resolve(entry.vehicle)
    if ev.result == "done" then
        dec_drop_count(entry.vehicle_key)
        if vehicle ~= nil and vehicle.alive then
            if entry.refresh then
                piloting.refresh(vehicle)
            end
            maybe_despawn_destroyed(vehicle)
        end
        return
    end
    local item = sim.resolve(entry.item)
    if item ~= nil and item.alive and vehicle ~= nil and vehicle.alive then
        if queue_cargo_drop(item, vehicle, entry.origin, entry.next_offset, entry.refresh) then
            return
        end
    end
    dec_drop_count(entry.vehicle_key)
    if vehicle ~= nil and vehicle.alive then
        maybe_despawn_destroyed(vehicle)
    end
end

local function ensure_canopy(vehicle: Handle): ()
    if not vehicle.alive then
        return
    end
    local init: unknown = sim.field.get(vehicle, CANOPY_INIT_FIELD)
    if init == true then
        return
    end
    sim.field.set({ entity = vehicle, key = CANOPY_INIT_FIELD, value = true })
    set_canopy(vehicle, piloting.is_piloted(vehicle))
end

local function ensure_clamp(vehicle: Handle, _actor: Handle): ()
    if not vehicle.alive then
        return
    end
    local spawned: unknown = sim.field.get(vehicle, CLAMP_SPAWNED_FIELD)
    if spawned == true then
        return
    end
    if #sim.seat.contents(vehicle, EQUIPMENT_SEAT) > 0 then
        sim.field.set({ entity = vehicle, key = CLAMP_SPAWNED_FIELD, value = true })
        return
    end
    local token = CLAMP_TOKEN_PREFIX .. tostring(vehicle)
    if clamp_spawning[token] then
        return
    end
    local at = vehicle.tile
    if at == nil then
        return
    end
    local refusal = sim.entity.spawn({ definition = CLAMP_PROTOTYPE, at = at, token = token })
    if refusal == nil then
        clamp_spawning[token] = true
        pending_clamps[token] = vehicle:ref()
    end
end

local function setup_all_ripleys(): ()
    local cursor: number? = nil
    while true do
        local page = sim.query.entities({ tag = RIPLEY_TAG, after = cursor })
        local entities = page.entities
        for i = 1, #entities do
            local ent = entities[i]
            if ent ~= nil and ent.alive then
                ensure_canopy(ent)
            end
        end
        if page.next_cursor == nil then
            break
        end
        cursor = page.next_cursor
    end
end

local function on_body_spawn_done(ev: BodySpawnDonePayload): ()
    ensure_canopy(ev.body)
end

local function on_initialize(ev: EntityInitializeDonePayload): ()
    if ev.result == "done" then
        ensure_canopy(ev.entity)
    end
end

local function on_spawn_done(ev: EntitySpawnDonePayload): ()
    local token = ev.token
    if type(token) ~= "string" or string.sub(token, 1, #CLAMP_TOKEN_PREFIX) ~= CLAMP_TOKEN_PREFIX then
        return
    end
    clamp_spawning[token] = nil
    local ref = pending_clamps[token]
    pending_clamps[token] = nil
    if ev.result ~= "done" or ev.entity == nil or ref == nil then
        return
    end
    local vehicle = sim.resolve(ref)
    if vehicle == nil or not vehicle.alive or not ev.entity.alive then
        return
    end
    sim.field.set({ entity = vehicle, key = CLAMP_SPAWNED_FIELD, value = true })
    if #sim.seat.contents(vehicle, EQUIPMENT_SEAT) == 0 then
        sim.entity.transfer({
            entity = ev.entity,
            to = { holder = vehicle, seat = EQUIPMENT_SEAT },
            reason = "equip",
            token = { kind = "ripley_equip" },
        })
    end
end

local function on_attack_swing(ev: AttackSwingPayload): boolean | { replaced: boolean }
    local implement: Handle? = if ev.implement ~= ev.actor then ev.implement else nil
    if piloting.on_attack_swing(ev.actor, ev.target, implement) then
        return true
    end
    return { replaced = false }
end

local function on_threshold_done(ev: BodyThresholdDonePayload): ()
    if ev.edge ~= "destroyed" then
        return
    end
    local vehicle = ev.body
    if not vehicle.alive then
        return
    end
    local already: unknown = sim.field.get(vehicle, DESTROYED_FIELD)
    if already == true then
        return
    end
    sim.field.set({ entity = vehicle, key = DESTROYED_FIELD, value = true })
    local origin = vehicle.tile
    local key = tostring(vehicle)
    local waiting_pilot = piloting.pilot_of(vehicle) ~= nil
    pending_despawns[key] = { ref = vehicle:ref(), waiting_pilot = waiting_pilot }
    piloting.eject(vehicle, DESTRUCTION_KNOCKDOWN_SECONDS)
    if origin ~= nil then
        drop_cargo(vehicle, origin)
        sim.entity.spawn({ definition = WRECKAGE_PROTOTYPE, at = origin })
    end
    maybe_despawn_destroyed(vehicle)
end

-- Register Ripley piloting config and handlers for `proto_id` / `body_plan`.
function ripley.install(proto_id: string, body_plan: string): ()
    piloting.register({
        prototype = proto_id,
        body_plan = body_plan,
        seat = COCKPIT_SEAT,
        camera_prefix = "ripley_",
        enter_delay = ENTER_DELAY,
        exit_delay = EXIT_DELAY,
        pry_delay = PRY_DELAY,
        require_empty_hands = true, -- mecha_mob_interaction.dm:37-40
        cargo_seat = CARGO_SEAT,
        cargo_capacity = CARGO_CAPACITY,
        sprite = "ripley",
        on_before_board = ensure_clamp,
        on_occupancy = set_canopy,
        on_ejected = function(vehicle: Handle, _entity: Handle)
            local pending = pending_despawns[tostring(vehicle)]
            if pending ~= nil then
                pending.waiting_pilot = false
            end
            maybe_despawn_destroyed(vehicle)
        end,
        on_unload = on_unload,
    })
    sim.define("tag", RIPLEY_TAG, {})
    sim.define("entity_field", CLAMP_SPAWNED_FIELD, {
        schema = "bool",
        replicate = "server",
    })
    sim.define("entity_field", CANOPY_INIT_FIELD, {
        schema = "bool",
        replicate = "server",
    })
    sim.define("entity_field", DESTROYED_FIELD, {
        schema = "bool",
        replicate = "server",
    })
    sim.handle("round.bootstrap", { kind = "react" }, function()
        pending_clamps = {}
        clamp_spawning = {}
        pending_unloads = {}
        pending_drop_counts = {}
        pending_despawns = {}
        setup_all_ripleys()
    end)
    sim.handle("round.start", { kind = "react" }, setup_all_ripleys)
    local function install_behavior(behavior: Definition): ()
        behavior:handle("body.spawn.done", { kind = "react", route = "lifecycle" }, on_body_spawn_done)
        behavior:handle("entity.initialize.done", { kind = "react" }, on_initialize)
        behavior:handle("mob.life", { kind = "react", route = "lifecycle" }, function(ev: MobLifePayload)
            ensure_canopy(ev.entity)
            piloting.sync_dirty(ev.entity)
        end)
        behavior:handle("attack.swing", { kind = "replace", route = "attack" }, on_attack_swing)
        behavior:handle("interaction.act", { kind = "replace", route = "act" }, piloting.on_act)
        behavior:handle("container.resist", { kind = "replace", route = "interact" }, piloting.on_resist)
        behavior:handle("body.threshold.done", { kind = "react", route = "threshold" }, on_threshold_done)
    end
    install_behavior(sim.define("behavior", "lunatic/tfs:" .. body_plan, { prototype = body_plan }))
    if proto_id ~= body_plan then
        install_behavior(sim.define("behavior", "lunatic/tfs:" .. proto_id .. "_body", { prototype = proto_id }))
    end
    sim.handle("entity.spawn.done", { kind = "react" }, on_spawn_done)
    sim.handle("entity.transfer.done", { kind = "react" }, on_transfer_done)
end

return table.freeze(ripley)
