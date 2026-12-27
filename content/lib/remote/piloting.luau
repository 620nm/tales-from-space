-- Generic cockpit piloting lifecycle over the engine's remote-control path.
-- Vehicles register their enclosure seat, delays, and optional cargo/state callbacks.

local knockdown = require("@lib/knockdown")

local piloting = {}

export type VehicleConfig = {
    prototype: string,
    body_plan: string,
    seat: string,
    camera_prefix: string,
    enter_delay: number,
    exit_delay: number,
    pry_delay: number,
    require_empty_hands: boolean?,
    cargo_seat: string?,
    cargo_capacity: number?,
    sprite: string?,
    on_before_board: ((vehicle: Handle, actor: Handle) -> ())?,
    can_board: ((vehicle: Handle) -> boolean)?,
    on_occupancy: ((vehicle: Handle, occupied: boolean, actor: Handle?) -> ())?,
    on_ejected: ((vehicle: Handle) -> ())?,
    build_cargo: ((vehicle: Handle) -> { CargoRow })?,
    on_unload: ((actor: Handle, vehicle: Handle, index: number) -> ())?,
}

export type CargoRow = {
    index: number,
    name: string,
}

export type CockpitView = {
    kind: "cockpit",
    camera_key: string,
    vehicle_name: string,
    vehicle_sprite: string?,
    integrity: number,
    max_integrity: number,
    cargo_count: number,
    cargo_capacity: number,
    linked: boolean,
    exiting: boolean,
    cargo: { CargoRow },
}

piloting.CHANNEL = "cockpit"
piloting.EXITING_FIELD = "lunatic/tfs:pilot_exiting"
piloting.LINKED_FIELD = "lunatic/tfs:pilot_linked"
piloting.CAMERA_KEY_FIELD = "lunatic/tfs:pilot_camera_key"
piloting.UNIT_SEQ_FIELD = "lunatic/tfs:pilot_unit_seq"

local MAX_CAMERA_KEY_BYTES = 32
local MAX_LABEL_BYTES = 128

local MSG_OCCUPIED = "lunatic/tfs:lib.piloting.occupied"
local MSG_HANDS_FULL = "lunatic/tfs:lib.piloting.hands_full"
local MSG_ALREADY_PILOTING = "lunatic/tfs:lib.piloting.already_piloting"
local MSG_ENTER_START = "lunatic/tfs:lib.piloting.enter_start"
local MSG_ENTER_ABORTED = "lunatic/tfs:lib.piloting.enter_aborted"
local MSG_LINK_REFUSED = "lunatic/tfs:lib.piloting.link_refused"
local MSG_NO_ROOM = "lunatic/tfs:lib.piloting.no_room"
local MSG_EXIT_START = "lunatic/tfs:lib.piloting.exit_start"
local MSG_EXIT_ABORTED = "lunatic/tfs:lib.piloting.exit_aborted"
local MSG_EJECTED = "lunatic/tfs:lib.piloting.ejected"
local MSG_PRY_START = "lunatic/tfs:lib.piloting.pry_start"
local MSG_PRY_ABORTED = "lunatic/tfs:lib.piloting.pry_aborted"
local MSG_PRY_EMPTY = "lunatic/tfs:lib.piloting.pry_empty"
local MSG_BUSY_EXITING = "lunatic/tfs:lib.piloting.busy_exiting"
local MSG_SUSPENDED = "lunatic/tfs:lib.piloting.suspended"

local COCKPIT_ACTIONS: { [string]: number } = { resume = 0, exit = 0, eject = 0, unload = 16 }
local SUSPEND_REASONS: { [string]: boolean } = { operator_unavailable = true, disconnected = true, staff_active = true }
local LANDING_OFFSETS: { { read x: number, read y: number } } = table.freeze({
    table.freeze({ x = 0, y = 0 }), table.freeze({ x = 0, y = -1 }), table.freeze({ x = 0, y = 1 }), table.freeze({ x = 1, y = 0 }), table.freeze({ x = -1, y = 0 }), table.freeze({ x = 1, y = -1 }), table.freeze({ x = -1, y = -1 }), table.freeze({ x = 1, y = 1 }), table.freeze({ x = -1, y = 1 }),
    table.freeze({ x = 0, y = -2 }), table.freeze({ x = 1, y = -2 }), table.freeze({ x = -1, y = -2 }), table.freeze({ x = 2, y = -2 }), table.freeze({ x = -2, y = -2 }), table.freeze({ x = 2, y = -1 }), table.freeze({ x = 2, y = 0 }), table.freeze({ x = 2, y = 1 }),
    table.freeze({ x = 2, y = 2 }), table.freeze({ x = 1, y = 2 }), table.freeze({ x = 0, y = 2 }), table.freeze({ x = -1, y = 2 }), table.freeze({ x = -2, y = 2 }), table.freeze({ x = -2, y = 1 }), table.freeze({ x = -2, y = 0 }), table.freeze({ x = -2, y = -1 }),
})

type PendingEnter = {
    actor: EntityRef,
    actor_key: string,
    vehicle: EntityRef,
    origin: TileAddress?,
}

type PendingExit = {
    entity: EntityRef,
    vehicle: EntityRef,
    origin: TileAddress,
    next_offset: number,
    finish_exit: boolean,
}

local handlers_registered = false
local next_unit_seq = 1
local next_transfer_seq = 1
local configs_by_proto: { [string]: VehicleConfig } = {}
local configs_by_plan: { [string]: VehicleConfig } = {}
local configs_by_prefix: { [string]: VehicleConfig } = {}
local vehicle_by_camera: { [string]: EntityRef } = {}
local entering_by_actor: { [string]: boolean } = {}
local pending_enters: { [number]: PendingEnter } = {}
local pending_exits: { [number]: PendingExit } = {}
local dirty_cockpits: { [string]: EntityRef } = {}
-- The integrity and cargo each open cockpit last showed, by vehicle key.
local shown_readings: { [string]: string } = {}

local function notify(
    recipient: Handle,
    key: string,
    args: { [string]: boolean | number | string | Quantity }?
): ()
    if recipient.alive then
        sim.message.send({ recipient = recipient, message = sim.msg(key, args or {}) })
    end
end

local function config_of(vehicle: Handle?): VehicleConfig?
    if vehicle == nil or not vehicle.alive then
        return nil
    end
    local proto = vehicle.prototype
    if proto ~= nil and configs_by_proto[proto] ~= nil then
        return configs_by_proto[proto]
    end
    local body = sim.body.read(vehicle)
    if body ~= nil then
        return configs_by_plan[body.plan] or configs_by_proto[body.plan]
    end
    return nil
end

local function config_for_camera(camera_key: string): VehicleConfig?
    local best_cfg: VehicleConfig? = nil
    local best_len = 0
    for prefix, cfg in configs_by_prefix do
        local len = #prefix
        if len > best_len and string.sub(camera_key, 1, len) == prefix then
            best_cfg = cfg
            best_len = len
        end
    end
    return best_cfg
end

local function sanitize_label(raw: string): string
    local stripped = string.gsub(raw, "%c", "")
    if #stripped <= MAX_LABEL_BYTES then
        return stripped
    end
    return string.sub(stripped, 1, MAX_LABEL_BYTES)
end

local function ensure_camera_key(vehicle: Handle, cfg: VehicleConfig): string
    local stored: unknown = sim.field.get(vehicle, piloting.CAMERA_KEY_FIELD)
    if type(stored) == "string" and stored ~= "" then
        vehicle_by_camera[stored] = vehicle:ref()
        return stored
    end
    local seq_raw: unknown = sim.field.get(vehicle, piloting.UNIT_SEQ_FIELD)
    local seq = if type(seq_raw) == "number" and seq_raw >= 1 then seq_raw else next_unit_seq
    if seq >= next_unit_seq then
        next_unit_seq = seq + 1
    end
    local suffix = tostring(seq)
    local max_prefix = MAX_CAMERA_KEY_BYTES - #suffix
    local prefix = if #cfg.camera_prefix > max_prefix
        then string.sub(cfg.camera_prefix, 1, max_prefix)
        else cfg.camera_prefix
    local key = prefix .. suffix
    sim.field.set({ entity = vehicle, key = piloting.UNIT_SEQ_FIELD, value = seq })
    sim.field.set({ entity = vehicle, key = piloting.CAMERA_KEY_FIELD, value = key })
    vehicle_by_camera[key] = vehicle:ref()
    return key
end

local function hands_empty(actor: Handle): boolean
    local rows = sim.inventory(actor, { nested = false })
    for i = 1, #rows do
        local row = rows[i]
        if row ~= nil and row.location.kind == "hand" then
            return false
        end
    end
    return true
end

local function actor_can_enter(actor: Handle): boolean
    if not actor.alive then
        return false
    end
    local body = sim.body.read(actor)
    if body == nil or not body.animate or not body.controllable then
        return false
    end
    return true
end

-- Whether something put out of a vehicle can cross this tile on its way to one
-- further off. Loose things and bodies let it by; walls and fittings do not.
local function lets_past(origin: TileAddress, dx: number, dy: number): boolean
    local tile = sim.map_tile(origin, origin.x + dx, origin.y + dy, origin.z)
    if tile == nil then
        return false
    end
    local solid = sim.solid_at(tile, "walk")
    if solid == nil then
        return true
    elseif solid.blocking then
        return false
    end
    for _, thing in solid.dense do
        if thing.anchored then
            return false
        end
    end
    return true
end

-- One step between touching tiles, past the panes and windoors on their edges.
local function edge_open(from: TileAddress, to: TileAddress?): boolean
    return to ~= nil and sim.query.crossing(from, to, "walk")
end

-- The tile `dx`, `dy` (at most two away) from a vehicle, or nil when only a way
-- through a wall, pane or shut door leads there: `sim.entity.transfer` never asks.
function piloting.landing_tile(origin: TileAddress, dx: number, dy: number): TileAddress?
    local near_x, near_y = math.clamp(dx, -1, 1), math.clamp(dy, -1, 1)
    if near_x ~= 0 and near_y ~= 0 and not (lets_past(origin, near_x, 0) or lets_past(origin, 0, near_y)) then
        return nil
    end
    local near = sim.map_tile(origin, origin.x + near_x, origin.y + near_y, origin.z)
    if near == nil or not edge_open(origin, near) then
        return nil
    elseif near_x == dx and near_y == dy then
        return near
    elseif not lets_past(origin, near_x, near_y) then
        return nil
    end
    local corner = near_x ~= dx and near_y ~= dy
    if corner and not (lets_past(origin, dx, near_y) or lets_past(origin, near_x, dy)) then
        return nil
    end
    local far = sim.map_tile(origin, origin.x + dx, origin.y + dy, origin.z)
    return if edge_open(near, far) then far else nil
end

local function tile_for_offset(origin: TileAddress, offset_index: number): TileAddress?
    local off = LANDING_OFFSETS[offset_index]
    return if off ~= nil then piloting.landing_tile(origin, off.x, off.y) else nil
end

local function tile_open(candidate: TileAddress): boolean
    local solid = sim.solid_at(candidate, "walk")
    if solid ~= nil and solid.blocking then return false end
    return #sim.query.range(candidate, 0, { kind = "body" }) == 0 and #sim.query.range(candidate, 0, { kind = "structure" }) == 0
end

local function queue_transfer_out(
    entity: Handle,
    vehicle: Handle,
    origin: TileAddress,
    start_offset: number,
    finish_exit: boolean
): boolean
    local first = start_offset
    if first == 1 and vehicle.alive then
        local vt = vehicle.tile
        if vt ~= nil and vt.x == origin.x and vt.y == origin.y and vt.z == origin.z then
            first = 2
        end
    end
    local picked_idx: number? = nil
    local picked_tile: TileAddress? = nil
    for idx = first, #LANDING_OFFSETS do
        local c = tile_for_offset(origin, idx)
        if c ~= nil and tile_open(c) then picked_idx, picked_tile = idx, c; break end
    end
    if picked_idx == nil then
        for idx = first, #LANDING_OFFSETS do
            local c = tile_for_offset(origin, idx)
            if c ~= nil then picked_idx, picked_tile = idx, c; break end
        end
    end
    if picked_idx == nil or picked_tile == nil then return false end
    local seq = next_transfer_seq
    next_transfer_seq += 1
    pending_exits[seq] = { entity = entity:ref(), vehicle = vehicle:ref(), origin = origin, next_offset = picked_idx + 1, finish_exit = finish_exit }
    sim.entity.transfer({ entity = entity, to = picked_tile, reason = "exit", token = { kind = "pilot_exit", seq = seq } })
    return true
end

local function build_view(vehicle: Handle, cfg: VehicleConfig): CockpitView
    local camera_key = ensure_camera_key(vehicle, cfg)
    local body = sim.body.read(vehicle)
    local integrity = if body ~= nil then math.max(0, math.floor(body.health)) else 0
    local max_integrity = if body ~= nil then math.max(1, math.floor(body.max_health)) else 1
    local cargo: { CargoRow } = {}
    if cfg.build_cargo ~= nil then
        cargo = cfg.build_cargo(vehicle)
    elseif cfg.cargo_seat ~= nil then
        local items = sim.seat.contents(vehicle, cfg.cargo_seat)
        for i = 1, #items do
            local item = items[i]
            cargo[#cargo + 1] = {
                index = i,
                name = if item ~= nil and item.name ~= nil then item.name else "cargo",
            }
        end
    end
    local exiting: unknown = sim.field.get(vehicle, piloting.EXITING_FIELD)
    local linked = piloting.is_linked(vehicle)
    return {
        kind = "cockpit",
        camera_key = camera_key,
        vehicle_name = vehicle.name or cfg.prototype,
        vehicle_sprite = cfg.sprite,
        integrity = integrity,
        max_integrity = max_integrity,
        cargo_count = #cargo,
        cargo_capacity = cfg.cargo_capacity or 0,
        linked = linked,
        exiting = exiting == true,
        cargo = cargo,
    }
end

local function readings_of(view: CockpitView): string
    local parts = { tostring(view.integrity) }
    for _, row in view.cargo do
        parts[#parts + 1] = row.name
    end
    return table.concat(parts, "|")
end

local function open_or_update_cockpit(
    actor: Handle,
    vehicle: Handle,
    cfg: VehicleConfig
): ()
    if not actor.alive or not vehicle.alive then
        return
    end
    local view = build_view(vehicle, cfg)
    local refusal = ui.open({
        viewer = actor,
        owner = vehicle,
        channel = piloting.CHANNEL,
        presentation_key = "cockpit",
        view = view,
        actions = COCKPIT_ACTIONS,
    })
    local key = tostring(vehicle)
    if refusal == "viewer_disabled" then
        dirty_cockpits[key] = vehicle:ref()
    else
        dirty_cockpits[key] = nil
        shown_readings[key] = readings_of(view)
    end
end

local function set_occupied(
    cfg: VehicleConfig,
    vehicle: Handle,
    occupied: boolean,
    actor: Handle?
): ()
    if cfg.on_occupancy ~= nil and vehicle.alive then
        cfg.on_occupancy(vehicle, occupied, actor)
    end
end

local function set_link_flag(vehicle: Handle, linked: boolean): ()
    if not vehicle.alive then
        return
    end
    if linked then
        sim.field.set({ entity = vehicle, key = piloting.LINKED_FIELD, value = true })
    else
        sim.field.clear({ entity = vehicle, key = piloting.LINKED_FIELD })
    end
end

local function start_link(
    actor: Handle,
    vehicle: Handle,
    cfg: VehicleConfig
): string?
    local mind = actor.mind
    local participant = if mind ~= nil then mind.player else nil
    if participant == nil then
        return "no_mind"
    end
    local key = ensure_camera_key(vehicle, cfg)
    local label = sanitize_label(vehicle.name or cfg.prototype)
    if label == "" then
        label = cfg.prototype
    end
    return sim.control.remote_start({
        participant = participant,
        target = vehicle,
        key = key,
        label = label,
        custody_anchor = vehicle,
        custody_seat = cfg.seat,
    })
end

local function on_remote_ended(ev: ControlRemoteEndedPayload): ()
    if ev.reason == "replaced" then
        return
    end
    local cfg = config_for_camera(ev.key)
    if cfg == nil then
        return
    end
    local vehicle = ev.target
    if vehicle == nil or not vehicle.alive then
        local ref = vehicle_by_camera[ev.key]
        vehicle = if ref ~= nil then sim.resolve(ref) else nil
    end
    if vehicle == nil or not vehicle.alive then
        local stale_ref = vehicle_by_camera[ev.key]
        vehicle_by_camera[ev.key] = nil
        if stale_ref ~= nil then
            for key, ref in dirty_cockpits do
                if ref == stale_ref then
                    dirty_cockpits[key] = nil
                end
            end
        end
        return
    end
    set_link_flag(vehicle, false)
    local pilot = piloting.pilot_of(vehicle)
    if pilot ~= nil and SUSPEND_REASONS[ev.reason] then
        open_or_update_cockpit(pilot, vehicle, cfg)
        if not actor_can_enter(pilot) then
            dirty_cockpits[tostring(vehicle)] = vehicle:ref()
        end
        if ev.reason ~= "disconnected" then
            notify(pilot, MSG_SUSPENDED)
        end
        return
    end
    if pilot ~= nil then
        open_or_update_cockpit(pilot, vehicle, cfg)
    else
        sim.field.clear({ entity = vehicle, key = piloting.EXITING_FIELD })
        set_occupied(cfg, vehicle, false)
        dirty_cockpits[tostring(vehicle)] = nil
        ui.close_all({ owner = vehicle, channel = piloting.CHANNEL })
    end
end

local function on_player_rejoin(ev: PlayerRejoinDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    local body = ev.body
    if not body.alive then
        return
    end
    local holder = sim.custody.holder(body)
    local cfg = config_of(holder)
    if holder == nil or cfg == nil then
        return
    end
    if piloting.pilot_of(holder) ~= body then
        return
    end
    set_link_flag(holder, false)
    open_or_update_cockpit(body, holder, cfg)
end

local function ensure_global_handlers(): ()
    if handlers_registered then
        return
    end
    handlers_registered = true
    sim.define("entity_field", piloting.EXITING_FIELD, {
        schema = "bool",
        replicate = "server",
    })
    sim.define("entity_field", piloting.LINKED_FIELD, {
        schema = "bool",
        replicate = "server",
    })
    sim.define("entity_field", piloting.CAMERA_KEY_FIELD, {
        schema = { kind = "str", max_bytes = MAX_CAMERA_KEY_BYTES },
        replicate = "server",
    })
    sim.define("entity_field", piloting.UNIT_SEQ_FIELD, {
        schema = "int",
        replicate = "server",
    })
    local messages = {
        MSG_OCCUPIED, MSG_HANDS_FULL, MSG_ALREADY_PILOTING, MSG_ENTER_START, MSG_ENTER_ABORTED,
        MSG_LINK_REFUSED, MSG_NO_ROOM, MSG_EXIT_START, MSG_EXIT_ABORTED, MSG_EJECTED,
        MSG_PRY_START, MSG_PRY_ABORTED, MSG_PRY_EMPTY, MSG_BUSY_EXITING, MSG_SUSPENDED,
    }
    for i = 1, #messages do
        sim.define("message", messages[i], { placeholders = {} })
    end
    sim.handle("round.bootstrap", { kind = "react" }, function()
        vehicle_by_camera = {}
        entering_by_actor = {}
        pending_enters = {}
        pending_exits = {}
        dirty_cockpits = {}
        shown_readings = {}
    end)
    sim.handle("control.remote.ended", { kind = "react" }, on_remote_ended)
    sim.handle("player.rejoin.done", { kind = "react" }, on_player_rejoin)
    sim.handle("entity.transfer.done", { kind = "react" }, function(ev: EntityTransferDonePayload)
        local tok = ev.token
        if type(tok) ~= "table" then
            return
        end
        local kind = tok.kind
        local seq = tok.seq
        if type(seq) ~= "number" then
            return
        end
        if kind == "pilot_enter" then
            local entry = pending_enters[seq]
            pending_enters[seq] = nil
            if entry == nil then
                return
            end
            entering_by_actor[entry.actor_key] = nil
            local actor = sim.resolve(entry.actor)
            local vehicle = sim.resolve(entry.vehicle)
            if actor == nil or not actor.alive then
                return
            end
            if ev.result ~= "done" or vehicle == nil or not vehicle.alive then
                notify(actor, MSG_LINK_REFUSED)
                return
            end
            local cfg = config_of(vehicle)
            if cfg == nil or (cfg.can_board ~= nil and not cfg.can_board(vehicle)) then
                local fallback = entry.origin or vehicle.tile
                if fallback ~= nil then
                    queue_transfer_out(actor, vehicle, fallback, 1, false)
                end
                notify(actor, MSG_LINK_REFUSED)
                return
            end
            local link_refusal = start_link(actor, vehicle, cfg)
            if link_refusal ~= nil then
                local fallback = entry.origin or vehicle.tile
                if fallback ~= nil then
                    queue_transfer_out(actor, vehicle, fallback, 1, false)
                end
                notify(actor, MSG_LINK_REFUSED)
                return
            end
            sim.field.clear({ entity = vehicle, key = piloting.EXITING_FIELD })
            set_link_flag(vehicle, true)
            set_occupied(cfg, vehicle, true, actor)
            open_or_update_cockpit(actor, vehicle, cfg)
        elseif kind == "pilot_exit" then
            local entry = pending_exits[seq]
            pending_exits[seq] = nil
            if entry == nil then
                return
            end
            local entity = sim.resolve(entry.entity)
            local vehicle = sim.resolve(entry.vehicle)
            if ev.result == "done" then
                if vehicle ~= nil and vehicle.alive then
                    local cfg = config_of(vehicle)
                    if entry.finish_exit then
                        sim.field.clear({ entity = vehicle, key = piloting.EXITING_FIELD })
                        dirty_cockpits[tostring(vehicle)] = nil
                        ui.close_all({ owner = vehicle, channel = piloting.CHANNEL })
                        if cfg ~= nil then
                            set_occupied(cfg, vehicle, false)
                        end
                    end
                    if cfg ~= nil and cfg.on_ejected ~= nil then
                        cfg.on_ejected(vehicle)
                    end
                end
                return
            end
            if vehicle ~= nil and vehicle.alive and entity ~= nil and entity.alive then
                if queue_transfer_out(entity, vehicle, entry.origin, entry.next_offset, entry.finish_exit) then
                    return
                end
                local cfg = config_of(vehicle)
                if entry.finish_exit then
                    sim.field.clear({ entity = vehicle, key = piloting.EXITING_FIELD })
                    if cfg ~= nil and piloting.pilot_of(vehicle) == entity then
                        open_or_update_cockpit(entity, vehicle, cfg)
                    end
                end
                if cfg ~= nil and cfg.on_ejected ~= nil then
                    cfg.on_ejected(vehicle)
                end
                notify(entity, MSG_NO_ROOM)
            elseif vehicle ~= nil and vehicle.alive then
                if entry.finish_exit then
                    sim.field.clear({ entity = vehicle, key = piloting.EXITING_FIELD })
                end
                local cfg = config_of(vehicle)
                if cfg ~= nil and cfg.on_ejected ~= nil then
                    cfg.on_ejected(vehicle)
                end
            end
        end
    end)
end

-- Register a piloted vehicle configuration and ensure shared lifecycle handlers exist.
function piloting.register(cfg: VehicleConfig): ()
    assert(#cfg.camera_prefix < MAX_CAMERA_KEY_BYTES - 4, "camera_prefix leaves no suffix room")
    ensure_global_handlers()
    configs_by_proto[cfg.prototype] = cfg
    configs_by_plan[cfg.body_plan] = cfg
    configs_by_prefix[cfg.camera_prefix] = cfg
end

-- Whether `entity` matches a registered piloted vehicle configuration.
function piloting.is_vehicle(entity: Handle): boolean
    return config_of(entity) ~= nil
end

-- Return the stored camera key for `vehicle`, if any.
function piloting.camera_key_of(vehicle: Handle): string?
    if not vehicle.alive then return nil end
    local stored: unknown = sim.field.get(vehicle, piloting.CAMERA_KEY_FIELD)
    return if type(stored) == "string" and stored ~= "" then stored else nil
end

-- Clear cached camera and dirty-HUD tracking using captured keys after despawn.
function piloting.cleanup_key(vehicle_key: string, camera_key: string?): ()
    dirty_cockpits[vehicle_key] = nil
    shown_readings[vehicle_key] = nil
    if camera_key ~= nil and camera_key ~= "" then vehicle_by_camera[camera_key] = nil end
end

-- Return the body currently seated in the vehicle's enclosure seat, if any.
function piloting.pilot_of(vehicle: Handle): Handle?
    local cfg = config_of(vehicle)
    if cfg == nil then
        return nil
    end
    local occupants = sim.seat.contents(vehicle, cfg.seat)
    return occupants[1]
end

-- Return the registered vehicle whose enclosure seat currently holds `actor`.
function piloting.vehicle_of(actor: Handle): Handle?
    if not actor.alive then
        return nil
    end
    local holder = sim.custody.holder(actor)
    local cfg = config_of(holder)
    if holder == nil or cfg == nil then
        return nil
    end
    if piloting.pilot_of(holder) == actor then
        return holder
    end
    return nil
end

-- Whether `vehicle` currently has a seated pilot.
function piloting.is_piloted(vehicle: Handle): boolean
    return piloting.pilot_of(vehicle) ~= nil
end

-- Whether `vehicle` currently has an active remote-control link.
function piloting.is_linked(vehicle: Handle): boolean
    if not vehicle.alive then
        return false
    end
    local raw: unknown = sim.field.get(vehicle, piloting.LINKED_FIELD)
    return raw == true
end

-- Whether `vehicle`'s pilot is mid-exit (equipment stays locked while true).
function piloting.is_exiting(vehicle: Handle): boolean
    if not vehicle.alive then
        return false
    end
    local raw: unknown = sim.field.get(vehicle, piloting.EXITING_FIELD)
    return raw == true
end

-- Refresh an open cockpit HUD for the vehicle's current pilot.
function piloting.refresh(vehicle: Handle): ()
    local cfg = config_of(vehicle)
    if cfg == nil then
        return
    end
    local pilot = piloting.pilot_of(vehicle)
    if pilot == nil then
        return
    end
    open_or_update_cockpit(pilot, vehicle, cfg)
end

-- Send a cockpit update deferred while the seated pilot was disabled, or one for
-- integrity or cargo that moved since the pilot was last shown them.
function piloting.sync(vehicle: Handle): ()
    local key = tostring(vehicle)
    local cfg = config_of(vehicle)
    if cfg == nil then
        dirty_cockpits[key] = nil
        return
    end
    local pilot = piloting.pilot_of(vehicle)
    if pilot == nil then
        dirty_cockpits[key] = nil
        return
    end
    if not actor_can_enter(pilot) then
        return
    end
    if dirty_cockpits[key] ~= nil or shown_readings[key] ~= readings_of(build_view(vehicle, cfg)) then
        open_or_update_cockpit(pilot, vehicle, cfg)
    end
end

-- Begin delayed boarding into `vehicle`'s enclosure seat and start remote control.
function piloting.enter(actor: Handle, vehicle: Handle): boolean
    local cfg = config_of(vehicle)
    if cfg == nil or not actor_can_enter(actor) then
        return false
    end
    if cfg.can_board ~= nil and not cfg.can_board(vehicle) then
        return false
    end
    if piloting.is_piloted(vehicle) then
        notify(actor, MSG_OCCUPIED)
        return false
    end
    if piloting.vehicle_of(actor) ~= nil then
        notify(actor, MSG_ALREADY_PILOTING)
        return false
    end
    local actor_key = tostring(actor)
    if entering_by_actor[actor_key] then
        notify(actor, MSG_ALREADY_PILOTING)
        return false
    end
    local mind = actor.mind
    if mind == nil or mind.player == nil then
        notify(actor, MSG_LINK_REFUSED)
        return false
    end
    if cfg.require_empty_hands and not hands_empty(actor) then
        notify(actor, MSG_HANDS_FULL)
        return false
    end
    entering_by_actor[actor_key] = true
    notify(actor, MSG_ENTER_START)
    sim.spawn_task(actor, function()
        if cfg.enter_delay > 0 then
            if sim.do_after(actor, cfg.enter_delay, { subject = vehicle }) ~= "ok" then
                entering_by_actor[actor_key] = nil
                notify(actor, MSG_ENTER_ABORTED)
                return
            end
        end
        if not actor_can_enter(actor) or not vehicle.alive then
            entering_by_actor[actor_key] = nil
            notify(actor, MSG_ENTER_ABORTED)
            return
        end
        if piloting.is_piloted(vehicle) then
            entering_by_actor[actor_key] = nil
            notify(actor, MSG_OCCUPIED)
            return
        end
        if piloting.vehicle_of(actor) ~= nil then
            entering_by_actor[actor_key] = nil
            notify(actor, MSG_ALREADY_PILOTING)
            return
        end
        if cfg.can_board ~= nil and not cfg.can_board(vehicle) then
            entering_by_actor[actor_key] = nil
            notify(actor, MSG_ENTER_ABORTED)
            return
        end
        if cfg.require_empty_hands and not hands_empty(actor) then
            entering_by_actor[actor_key] = nil
            notify(actor, MSG_HANDS_FULL)
            return
        end
        local origin = vehicle.tile
        if cfg.on_before_board ~= nil then
            cfg.on_before_board(vehicle, actor)
        end
        local seq = next_transfer_seq
        next_transfer_seq += 1
        pending_enters[seq] = {
            actor = actor:ref(),
            actor_key = actor_key,
            vehicle = vehicle:ref(),
            origin = origin,
        }
        sim.entity.transfer({
            entity = actor,
            to = { holder = vehicle, seat = cfg.seat },
            reason = "enter",
            token = { kind = "pilot_enter", seq = seq },
        })
    end)
    return true
end

-- Resume remote control for a seated pilot whose link was suspended.
function piloting.resume(actor: Handle, vehicle: Handle): boolean
    local cfg = config_of(vehicle)
    if cfg == nil or piloting.pilot_of(vehicle) ~= actor or not actor_can_enter(actor) then
        return false
    end
    if cfg.can_board ~= nil and not cfg.can_board(vehicle) then
        return false
    end
    if piloting.is_exiting(vehicle) then
        notify(actor, MSG_BUSY_EXITING)
        return false
    end
    local refusal = start_link(actor, vehicle, cfg)
    if refusal ~= nil then
        set_link_flag(vehicle, false)
        notify(actor, MSG_LINK_REFUSED)
        open_or_update_cockpit(actor, vehicle, cfg)
        return false
    end
    sim.field.clear({ entity = vehicle, key = piloting.EXITING_FIELD })
    set_link_flag(vehicle, true)
    set_occupied(cfg, vehicle, true)
    open_or_update_cockpit(actor, vehicle, cfg)
    return true
end

-- Begin delayed exit from `vehicle`, locking equipment during the exit wait.
-- Mirrors tgstation `mecha_mob_interaction.dm:219-227` (`is_currently_ejecting`).
function piloting.exit(actor: Handle, vehicle: Handle): boolean
    local cfg = config_of(vehicle)
    if cfg == nil or piloting.pilot_of(vehicle) ~= actor then
        return false
    end
    if piloting.is_exiting(vehicle) then
        notify(actor, MSG_BUSY_EXITING)
        return false
    end
    sim.field.set({ entity = vehicle, key = piloting.EXITING_FIELD, value = true })
    open_or_update_cockpit(actor, vehicle, cfg)
    notify(actor, MSG_EXIT_START)
    sim.spawn_task(actor, function()
        if cfg.exit_delay > 0 then
            if sim.do_after(actor, cfg.exit_delay, { inside = vehicle }) ~= "ok" then
                if vehicle.alive then
                    sim.field.clear({ entity = vehicle, key = piloting.EXITING_FIELD })
                end
                notify(actor, MSG_EXIT_ABORTED)
                if piloting.pilot_of(vehicle) == actor then
                    open_or_update_cockpit(actor, vehicle, cfg)
                end
                return
            end
        end
        if not vehicle.alive or piloting.pilot_of(vehicle) ~= actor then
            if vehicle.alive then
                sim.field.clear({ entity = vehicle, key = piloting.EXITING_FIELD })
            end
            return
        end
        local origin = vehicle.tile
        if origin == nil then
            sim.field.clear({ entity = vehicle, key = piloting.EXITING_FIELD })
            notify(actor, MSG_NO_ROOM)
            return
        end
        local mind = actor.mind
        local participant = if mind ~= nil then mind.player else nil
        local camera_key = ensure_camera_key(vehicle, cfg)
        if participant ~= nil then
            sim.control.remote_stop({ participant = participant, key = camera_key })
        end
        set_link_flag(vehicle, false)
        if not queue_transfer_out(actor, vehicle, origin, 1, true) then
            sim.field.clear({ entity = vehicle, key = piloting.EXITING_FIELD })
            open_or_update_cockpit(actor, vehicle, cfg)
            notify(actor, MSG_NO_ROOM)
            return
        end
    end)
    return true
end

-- Immediately eject any seated pilot, optionally knocking them down.
function piloting.eject(vehicle: Handle, knockdown_seconds: number?): Handle?
    local cfg = config_of(vehicle)
    if cfg == nil then
        return nil
    end
    local pilot = piloting.pilot_of(vehicle)
    set_link_flag(vehicle, false)
    sim.field.clear({ entity = vehicle, key = piloting.EXITING_FIELD })
    if pilot == nil then
        dirty_cockpits[tostring(vehicle)] = nil
        set_occupied(cfg, vehicle, false)
        return nil
    end
    local origin = vehicle.tile
    local mind = pilot.mind
    local participant = if mind ~= nil then mind.player else nil
    local camera_key = ensure_camera_key(vehicle, cfg)
    if participant ~= nil then
        sim.control.remote_stop({ participant = participant, key = camera_key })
    end
    local queued = origin ~= nil and queue_transfer_out(pilot, vehicle, origin, 1, true)
    if not queued then
        open_or_update_cockpit(pilot, vehicle, cfg)
        notify(pilot, MSG_NO_ROOM)
        if cfg.on_ejected ~= nil then
            cfg.on_ejected(vehicle)
        end
        return pilot
    end
    if knockdown_seconds ~= nil and knockdown_seconds > 0 and pilot.alive then
        knockdown.floor(pilot, knockdown_seconds)
    end
    notify(pilot, MSG_EJECTED)
    return pilot
end

-- Outsider pry wait that forcibly ejects the current pilot.
function piloting.force_remove(actor: Handle, vehicle: Handle): boolean
    local cfg = config_of(vehicle)
    if cfg == nil or not actor_can_enter(actor) then
        return false
    end
    if piloting.pilot_of(vehicle) == nil then
        notify(actor, MSG_PRY_EMPTY)
        return false
    end
    notify(actor, MSG_PRY_START)
    sim.spawn_task(actor, function()
        if cfg.pry_delay > 0 then
            if sim.do_after(actor, cfg.pry_delay, { subject = vehicle }) ~= "ok" then
                notify(actor, MSG_PRY_ABORTED)
                return
            end
        end
        if not vehicle.alive or piloting.pilot_of(vehicle) == nil then
            notify(actor, MSG_PRY_EMPTY)
            return
        end
        piloting.eject(vehicle, nil)
    end)
    return true
end

-- Handle cockpit document actions (`resume`, `exit`, `eject`, `unload`).
function piloting.on_act(ev: InteractionActPayload): { replaced: boolean }
    if ev.channel ~= piloting.CHANNEL then
        return { replaced = false }
    end
    local vehicle = ev.subject
    local actor = ev.actor
    local cfg = config_of(vehicle)
    if cfg == nil or piloting.pilot_of(vehicle) ~= actor then
        return { replaced = true }
    end
    if ev.action == "resume" then
        piloting.resume(actor, vehicle)
    elseif ev.action == "exit" then
        piloting.exit(actor, vehicle)
    elseif ev.action == "eject" then
        piloting.eject(vehicle, nil)
    elseif ev.action == "unload" and cfg.on_unload ~= nil then
        if piloting.is_exiting(vehicle) then
            notify(actor, MSG_BUSY_EXITING)
        else
            local index = if type(ev.value) == "string" then tonumber(ev.value) else nil
            if index ~= nil and index >= 1 and index // 1 == index then
                cfg.on_unload(actor, vehicle, index)
            end
        end
    end
    return { replaced = true }
end

-- Handle `attack.swing` against a registered piloted vehicle: empty hand boards,
-- crowbar forces out a seated pilot (or refuses boarding if empty), else declines.
function piloting.on_attack_swing(actor: Handle, target: Handle, implement: Handle?): boolean
    local cfg = config_of(target)
    if cfg == nil then
        return false
    end
    if implement == nil then
        if cfg.can_board ~= nil and not cfg.can_board(target) then
            return false
        end
        piloting.enter(actor, target)
        return true
    end
    if implement.prototype == "crowbar" then
        if piloting.is_piloted(target) then
            piloting.force_remove(actor, target)
        elseif cfg.can_board == nil or cfg.can_board(target) then
            piloting.enter(actor, target)
        end
        return true
    end
    return false
end

-- Handle `container.resist` for a seated pilot: reopen UI or start exit.
function piloting.on_resist(ev: ContainerResistPayload): { replaced: boolean }
    local vehicle = ev.subject
    local actor = ev.actor
    local cfg = config_of(vehicle)
    if cfg == nil or piloting.pilot_of(vehicle) ~= actor then
        return { replaced = false }
    end
    piloting.exit(actor, vehicle)
    return { replaced = true }
end

return table.freeze(piloting)
