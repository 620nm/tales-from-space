-- Pairs each network box with its commissioned android and owns AI pilots.
local android_shell = require("@lib/remote/android_shell")
local areas = require("@lib/areas")
local hosts = require("@lib/station_ai/hosts")
local network = require("@lib/station_ai/network")
local services = require("@lib/station_ai/services")
local tile_key = require("@lib/tile_key")
local ui_label = require("@lib/ui_label")

local shell = {}

type Repair = {
    name: string,
    instruction: ui_label.PackLabel,
    hand_action: services.HandAction?,
    status: ui_label.PackLabel,
    area: string?,
    x: number,
    y: number,
    z: number,
    distance: number,
}

export type Row = {
    repair: Repair?,
    id: string,
    name: string,
    area: string?,
    x: number,
    y: number,
    z: number,
}

export type Pilot = {
    id: string,
    name: string,
    camera_key: string,
    repair: Repair?,
}

type ActivePilot = {
    relay: EntityRef,
    target: EntityRef?,
    id: string,
    camera_key: string,
    repair: network.Address?,
}

local PAIR_ID_FIELD = "lunatic/tfs:station_ai_shell_id"
local PILOT_KEY_FIELD = "lunatic/tfs:station_ai_pilot_key"
local CAMERA_PREFIX = "station_ai_"
local MAX_ID_BYTES = 32
-- Player.key includes the pk_ prefix before the 64 profile digits.
local MAX_PLAYER_KEY_BYTES = 67

local registered = false
local active_by_player: { [string]: ActivePilot } = {}

local function text_field(entity: Handle, key: string): string?
    if not entity.alive then
        return nil
    end
    local raw: unknown = sim.field.get(entity, key)
    return if type(raw) == "string" and raw ~= "" then raw else nil
end

local function camera_key(id: string): string
    return CAMERA_PREFIX .. id
end

local function online_node(entity: Handle, role: string): boolean
    if not entity.alive then
        return false
    end
    local link = sim.link_state(entity)
    return link ~= nil and link.role == role and not link.suspended and link.state == "online"
end

local function same_instance(left: Handle, right: Handle): boolean
    local left_tile = left.tile
    local right_tile = right.tile
    return left_tile ~= nil and right_tile ~= nil and left_tile.instance == right_tile.instance
end

local function same_tile(left: Handle, right: Handle): boolean
    local left_tile = left.tile
    local right_tile = right.tile
    return left_tile ~= nil
        and right_tile ~= nil
        and left_tile.instance == right_tile.instance
        and left_tile.x == right_tile.x
        and left_tile.y == right_tile.y
        and left_tile.z == right_tile.z
end

local function in_uplink_tree(uplink: Handle, relay: Handle): boolean
    local wanted = relay:ref()
    for _, member in sim.query.link_tree(uplink) do
        if member:ref() == wanted then
            return true
        end
    end
    return false
end

local function paired_shell(relay: Handle): (string?, Handle?)
    local id = text_field(relay, PAIR_ID_FIELD)
    if id == nil then
        return nil, nil
    end
    local target = android_shell.resolve(id)
    if target == nil or not target.alive or not android_shell.is_android(target) then
        return nil, nil
    end
    if android_shell.ensure_id(target) ~= id then
        return nil, nil
    end
    return id, target
end

local function usable_shell_tile(target: Handle): TileAddress?
    if not target.alive or not android_shell.is_android(target) or target.mind ~= nil then
        return nil
    end
    local tile = target.tile
    if tile == nil then
        return nil
    end
    local body = sim.body.read(target)
    if body == nil or not body.viable then
        return nil
    end
    for _, threshold in body.thresholds do
        if threshold == "dead" or threshold == "undone" then
            return nil
        end
    end
    return tile
end

local function relay_is_current(relay: Handle): boolean
    return relay.alive and hosts.is_network_box(relay.prototype) and online_node(relay, "hub")
end

local function clear_active(player_key: string, active: ActivePilot): ()
    active_by_player[player_key] = nil
    local relay = sim.resolve(active.relay)
    if relay ~= nil and relay.alive and text_field(relay, PILOT_KEY_FIELD) == player_key then
        sim.field.clear({ entity = relay, key = PILOT_KEY_FIELD })
    end
end

local function active_for(player: Player, directory: network.Directory?): ActivePilot?
    local cached = active_by_player[player.key]
    if cached ~= nil then
        local relay = sim.resolve(cached.relay)
        if relay ~= nil and relay.alive and text_field(relay, PILOT_KEY_FIELD) == player.key then
            return cached
        end
        sim.control.remote_stop({ participant = player, key = cached.camera_key })
        active_by_player[player.key] = nil
    end
    if directory == nil then
        return nil
    end
    for _, relay in directory.relays do
        if relay.alive and text_field(relay, PILOT_KEY_FIELD) == player.key then
            local id = text_field(relay, PAIR_ID_FIELD)
            if id ~= nil then
                local target = android_shell.resolve(id)
                local active: ActivePilot = {
                    relay = relay:ref(),
                    target = if target ~= nil then target:ref() else nil,
                    id = id,
                    camera_key = camera_key(id),
                    repair = nil,
                }
                active_by_player[player.key] = active
                return active
            end
        end
    end
    return nil
end

local function commission(
    relay: Handle,
    paired_ids: { [string]: boolean },
    boxes_per_tile: { [string]: number }
): ()
    if not relay.alive or not hosts.is_network_box(relay.prototype) or text_field(relay, PAIR_ID_FIELD) ~= nil then
        return
    end
    local tile = relay.tile
    if tile == nil or boxes_per_tile[tile_key.of(tile)] ~= 1 then
        return
    end
    local eligible: Handle? = nil
    local eligible_count = 0
    local page = sim.query.things({
        center = tile,
        shape = { circle = { radius = 0 } },
        filter = { kind = "body", placement = "placed" },
    })
    if page.cut_short then
        return
    end
    for _, target in page.rows do
        if usable_shell_tile(target) then
            local existing = android_shell.id_of(target)
            if existing == nil or paired_ids[existing] ~= true then
                eligible = target
                eligible_count += 1
            end
        end
    end
    if eligible_count == 1 and eligible ~= nil then
        local id = android_shell.ensure_id(eligible)
        if not paired_ids[id] and sim.field.set({ entity = relay, key = PAIR_ID_FIELD, value = id }) == nil then
            paired_ids[id] = true
        end
    end
end

local function commission_boxes(instance: MapInstance?): ()
    local boxes: { Handle } = {}
    local boxes_per_tile: { [string]: number } = {}
    local paired_ids: { [string]: boolean } = {}
    for _, box in hosts.boxes("fitted") do
        local tile = box.tile
        if tile == nil or (instance ~= nil and tile.instance ~= instance) then
            continue
        end
        boxes[#boxes + 1] = box
        local key = tile_key.of(tile)
        boxes_per_tile[key] = (boxes_per_tile[key] or 0) + 1
        local id = text_field(box, PAIR_ID_FIELD)
        if id ~= nil then
            paired_ids[id] = true
        end
    end
    for _, box in boxes do
        commission(box, paired_ids, boxes_per_tile)
    end
end

-- Register relay pairing fields and its commissioning handlers once.
function shell.register(): ()
    if registered then
        return
    end
    registered = true
    android_shell.register_fields()
    sim.define("entity_field", PAIR_ID_FIELD, {
        schema = { kind = "str", max_bytes = MAX_ID_BYTES },
        replicate = "server",
    })
    sim.define("entity_field", PILOT_KEY_FIELD, {
        schema = { kind = "str", max_bytes = MAX_PLAYER_KEY_BYTES },
        replicate = "server",
    })
    sim.handle("round.start", { kind = "react" }, function()
        commission_boxes(nil)
    end)
    -- A map posted after round start has its own relays and parked shells.
    sim.handle("player.join.done", { kind = "react" }, function(ev: PlayerJoinDonePayload)
        if ev.result ~= "done" or ev.tag ~= "ai" or ev.body == nil then
            return
        end
        local at = ev.body.tile
        if at ~= nil then
            local instance = at.instance
            if instance ~= sim.join_instance() then
                commission_boxes(instance)
            end
        end
    end)
end

-- The tile distance on this deck promises no walkable route.
-- Break distance ties by device name and address.
local function device_distance(
    at: TileAddress,
    node: network.Node,
    positions: network.TileObservations?
): (number?, TileAddress?)
    local tile = network.tile(node, positions)
    if tile == nil or tile.instance ~= at.instance or tile.z ~= at.z then
        return nil, nil
    end
    return math.max(math.abs(tile.x - at.x), math.abs(tile.y - at.y)), tile
end

-- The directory contains only online devices in the core's tree. Keep parked
-- shells off the deployment list until a hub can carry them again.
local function covered(
    at: TileAddress,
    directory: network.Directory,
    positions: network.TileObservations?
): boolean
    for _, node in directory.devices do
        local radius = node.link.radius
        if node.link.role == "hub" and radius ~= nil then
            local distance = device_distance(at, node, positions)
            if distance ~= nil and distance <= radius then
                return true
            end
        end
    end
    return false
end

local function repair_view(tile: TileAddress, node: network.Node, distance: number): Repair?
    local instruction = node.instruction
    if instruction == nil then
        return nil
    end
    return {
        name = node.name,
        instruction = instruction,
        hand_action = nil,
        status = node.status,
        area = areas.name(tile),
        x = tile.x,
        y = tile.y,
        z = tile.z,
        distance = distance,
    }
end

local function nearest_repair(
    at: TileAddress,
    repairs: { network.Node },
    positions: network.TileObservations?
): (network.Node?, number?, TileAddress?)
    local best: network.Node? = nil
    local best_distance: number? = nil
    local best_tile: TileAddress? = nil
    for _, node in repairs do
        local distance, tile = device_distance(at, node, positions)
        local previous = best
        if distance ~= nil and (best_distance == nil
            or distance < best_distance
            or (distance == best_distance and previous ~= nil and network.by_name(node, previous)))
        then
            best = node
            best_distance = distance
            best_tile = tile
        end
    end
    return best, best_distance, best_tile
end

local function pinned_repair(
    pilot: Handle,
    at: TileAddress,
    directory: network.Directory,
    address: network.Address?
): Repair?
    local node = network.resolve(directory, address)
    if node == nil then
        return nil
    end
    local distance, tile = device_distance(at, node, nil)
    if distance == nil or tile == nil then
        return nil
    end
    local repair = repair_view(tile, node, distance)
    if repair ~= nil then
        local instruction, hand_action = services.pilot_instruction(node.target, node.link, pilot)
        if instruction ~= nil then
            repair.instruction = instruction
        end
        repair.hand_action = hand_action
    end
    return repair
end

-- List healthy, placed shells on the supplied live relay set.
function shell.list(directory: network.Directory, positions: network.TileObservations?): { Row }
    local out: { Row } = {}
    local seen: { [string]: boolean } = {}
    for _, relay in directory.relays do
        if not relay_is_current(relay) or text_field(relay, PILOT_KEY_FIELD) ~= nil then
            continue
        end
        local id, target = paired_shell(relay)
        if id == nil or seen[id] or target == nil then
            continue
        end
        local tile = usable_shell_tile(target)
        if tile == nil then
            continue
        end
        local relay_tile = relay.tile
        if relay_tile ~= nil and relay_tile.instance == tile.instance then
            seen[id] = true
            if positions == nil and #directory.relays > 1 then
                positions = {}
            end
            if not covered(tile, directory, positions) then
                continue
            end
            local node, distance, destination = nearest_repair(tile, directory.repairs, positions)
            local repair = if node ~= nil and distance ~= nil and destination ~= nil
                then repair_view(destination, node, distance) else nil
            out[#out + 1] = {
                id = id,
                name = target.name or id,
                area = areas.name(tile),
                x = tile.x,
                y = tile.y,
                z = tile.z,
                repair = repair,
            }
        end
    end
    table.sort(out, function(left: Row, right: Row): boolean
        return left.id < right.id
    end)
    return out
end

-- Start a generation-safe native remote session through one live network relay.
function shell.deploy(player: Player, directory: network.Directory, id: string): boolean
    local uplink = directory.uplink
    local actor = player.body
    if
        player.key == ""
        or actor == nil
        or uplink == nil
        or not online_node(uplink, "hub")
        or not same_tile(actor, uplink)
    then
        return false
    end
    local previous = active_for(player, directory)
    if previous ~= nil and previous.id == id then
        local pilot = shell.reconcile(player, directory)
        if pilot ~= nil and pilot.id == id then
            return true
        end
    end
    local chosen_relay: Handle? = nil
    local chosen_target: Handle? = nil
    for _, relay in directory.relays do
        if relay_is_current(relay) and in_uplink_tree(uplink, relay) and same_instance(uplink, relay) then
            local paired_id, target = paired_shell(relay)
            if paired_id == id and target ~= nil and usable_shell_tile(target) and same_instance(relay, target) then
                local owner = text_field(relay, PILOT_KEY_FIELD)
                if owner == nil or owner == player.key then
                    chosen_relay = relay
                    chosen_target = target
                    break
                end
            end
        end
    end
    if chosen_relay == nil or chosen_target == nil then
        return false
    end
    local target_tile = chosen_target.tile
    if target_tile == nil or not covered(target_tile, directory, nil) then
        return false
    end
    if previous ~= nil then
        shell.recall(player)
    end
    if sim.field.set({ entity = chosen_relay, key = PILOT_KEY_FIELD, value = player.key }) ~= nil then
        return false
    end
    local key = camera_key(id)
    local refusal = sim.control.remote_start({
        participant = player,
        target = chosen_target,
        key = key,
        label = id,
        custody_anchor = uplink,
        custody_peer = chosen_relay,
    })
    if refusal ~= nil then
        sim.field.clear({ entity = chosen_relay, key = PILOT_KEY_FIELD })
        return false
    end
    local repair_address: network.Address? = nil
    local suggested = nearest_repair(target_tile, directory.repairs, nil)
    if suggested ~= nil then
        repair_address = network.address(suggested)
    end
    active_by_player[player.key] = {
        relay = chosen_relay:ref(),
        target = chosen_target:ref(),
        id = id,
        camera_key = key,
        repair = repair_address,
    }
    return true
end

-- End the active station AI remote session, if one is recorded for the player.
function shell.recall(player: Player): ()
    local active = active_for(player, nil)
    if active == nil then
        return
    end
    sim.control.remote_stop({ participant = player, key = active.camera_key })
    clear_active(player.key, active)
end

-- Revoke a pilot when the uplink, relay, shell or instance relationship is lost.
function shell.reconcile(player: Player, directory: network.Directory): Pilot?
    local active = active_for(player, directory)
    if active == nil then
        return nil
    end
    local uplink = directory.uplink
    local relays = directory.relays
    local relay = sim.resolve(active.relay)
    local target = if active.target ~= nil then sim.resolve(active.target) else nil
    local actor = player.body
    local valid = uplink ~= nil and actor ~= nil and online_node(uplink, "hub") and same_tile(actor, uplink)
    if relay == nil or target == nil or not relay_is_current(relay) or not usable_shell_tile(target) then
        valid = false
    end
    if relay ~= nil and uplink ~= nil and (not in_uplink_tree(uplink, relay) or not same_instance(uplink, relay)) then
        valid = false
    end
    if relay ~= nil and target ~= nil and (not same_instance(relay, target) or text_field(relay, PAIR_ID_FIELD) ~= active.id) then
        valid = false
    end
    local listed = false
    if relay ~= nil then
        local wanted = relay:ref()
        for _, candidate in relays do
            if candidate.alive and candidate:ref() == wanted then
                listed = true
                break
            end
        end
    end
    if not listed then
        valid = false
    end
    if not valid or relay == nil or target == nil then
        sim.control.remote_stop({ participant = player, key = active.camera_key })
        clear_active(player.key, active)
        return nil
    end
    local id = android_shell.ensure_id(target)
    if id ~= active.id then
        sim.control.remote_stop({ participant = player, key = active.camera_key })
        clear_active(player.key, active)
        return nil
    end
    local target_tile = target.tile
    if target_tile == nil then
        sim.control.remote_stop({ participant = player, key = active.camera_key })
        clear_active(player.key, active)
        return nil
    end
    local repair = pinned_repair(target, target_tile, directory, active.repair)
    if repair == nil then
        active.repair = nil
    end
    return {
        id = id,
        name = target.name or id,
        camera_key = active.camera_key,
        repair = repair,
    }
end

-- Clean one matching end event; a station AI camera uses its ID-scoped key.
function shell.ended(ev: ControlRemoteEndedPayload): boolean
    if string.sub(ev.key, 1, #CAMERA_PREFIX) ~= CAMERA_PREFIX then
        return false
    end
    local active = active_for(ev.participant, nil)
    if active == nil or active.camera_key ~= ev.key then
        return false
    end
    if ev.target ~= nil then
        local ended_id = android_shell.id_of(ev.target)
        if ended_id ~= nil and ended_id ~= active.id then
            return false
        end
    end
    clear_active(ev.participant.key, active)
    return true
end

-- Clear round-scoped pilot assignments before the next world is loaded.
function shell.reset(): ()
    for _, relay in hosts.boxes("all") do
        if text_field(relay, PILOT_KEY_FIELD) ~= nil then
            sim.field.clear({ entity = relay, key = PILOT_KEY_FIELD })
        end
    end
    table.clear(active_by_player)
end

return table.freeze(shell)
