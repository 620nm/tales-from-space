-- Security camera network membership, service advertisement, appearance state,
-- and watcher reference counts. Cameras tap a power cable directly on their own
-- tile for power and panel hardwiring (`tap = true`, `auto_join = "tap"`), and
-- otherwise power from a utility outlet port and auto-connect wirelessly to the
-- nearest reachable online access point.

local device_networking = require("@lib/device_networking")
local research_awards = require("@lib/research/awards")

local camera_network = {}

type PendingRestore = {
    camera: Handle,
    actor: Handle,
    tick: number,
}

export type CameraEntry = {
    mac: string,
    name: string,
    entity: Handle,
}

export type CameraVisitor = (mac: string, advertised_name: string?, camera: Handle) -> ()

camera_network.PROTOTYPE = "security_camera"
camera_network.SERVICE = "camera.feed"
camera_network.TAG_FIELD = "lunatic/tfs:camera_tag"
camera_network.DEACTIVATED_FIELD = "lunatic/tfs:camera_deactivated"
camera_network.RECONNECT_TAG = "lunatic/tfs:camera_reconnect"
camera_network.RECONNECT_SWEEP = "lunatic/tfs:camera_reconnect_sweep"
camera_network.RECONNECT_SECONDS = 2

local MESSAGE_PREFIX = "lunatic/tfs:lib.security_camera."
camera_network.MSG_DEACTIVATED = MESSAGE_PREFIX .. "deactivated"
camera_network.MSG_REACTIVATED = MESSAGE_PREFIX .. "reactivated"
camera_network.MSG_NEEDS_POWER = MESSAGE_PREFIX .. "needs_power"
camera_network.MSG_STATUS = MESSAGE_PREFIX .. "status"
camera_network.MSG_STATUS_OFFLINE = MESSAGE_PREFIX .. "status_offline"

local MAX_DIRECTORY_CURSOR = 32 * 32
local RESTORE_ACTOR_TTL_SECONDS = 30

local spawned_cameras: { [string]: Handle } = {}
local cameras_by_mac: { [string]: Handle } = {}
local watcher_counts: { [string]: number } = {}
local advertised_mac: { [string]: string } = {}
local advertised_label: { [string]: string } = {}
local unavailable_listeners: { (string) -> () } = {}
-- Deterministic insertion-ordered initiating actors for async camera joins
-- (never keyed by Handle).
local pending_restores: { PendingRestore } = {}

local function prune_pending_restores(now: number): ()
    local max_age = sim.ticks(RESTORE_ACTOR_TTL_SECONDS)
    local write_idx = 1
    for read_idx = 1, #pending_restores do
        local entry = pending_restores[read_idx]
        if entry.camera.alive and entry.actor.alive and now - entry.tick <= max_age then
            if write_idx ~= read_idx then
                pending_restores[write_idx] = entry
            end
            write_idx += 1
        end
    end
    for idx = write_idx, #pending_restores do
        pending_restores[idx] = nil
    end
end

local function remember_restore_actor(camera: Handle, actor: Handle): ()
    local now = sim.tick()
    prune_pending_restores(now)
    for _, entry in pending_restores do
        if entry.camera == camera then
            entry.actor = actor
            entry.tick = now
            return
        end
    end
    pending_restores[#pending_restores + 1] = {
        camera = camera,
        actor = actor,
        tick = now,
    }
end

local function take_restore_actor(camera: Handle): Handle?
    prune_pending_restores(sim.tick())
    for idx = 1, #pending_restores do
        local entry = pending_restores[idx]
        if entry.camera == camera then
            local actor = entry.actor
            for shift = idx, #pending_restores - 1 do
                pending_restores[shift] = pending_restores[shift + 1]
            end
            pending_restores[#pending_restores] = nil
            return actor
        end
    end
    return nil
end

local function notify_unavailable(mac: string): ()
    for _, listener in unavailable_listeners do
        listener(mac)
    end
end

local function sorted_handle_keys(map: { [string]: Handle }): { string }
    local keys: { string } = {}
    for key in map do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local function prune_dead_cameras(): ()
    for _, key in sorted_handle_keys(spawned_cameras) do
        local camera = spawned_cameras[key]
        if camera ~= nil and not camera.alive then
            spawned_cameras[key] = nil
            local prev_mac = advertised_mac[key]
            advertised_mac[key] = nil
            advertised_label[key] = nil
            if prev_mac ~= nil then
                cameras_by_mac[prev_mac] = nil
                watcher_counts[prev_mac] = nil
                notify_unavailable(prev_mac)
            end
        end
    end
    for _, mac in sorted_handle_keys(cameras_by_mac) do
        local camera = cameras_by_mac[mac]
        if camera ~= nil and not camera.alive then
            cameras_by_mac[mac] = nil
            watcher_counts[mac] = nil
            notify_unavailable(mac)
        end
    end
end

function camera_network.message_keys(): { { key: string, placeholders: { string } } }
    return {
        { key = camera_network.MSG_DEACTIVATED, placeholders = {} },
        { key = camera_network.MSG_REACTIVATED, placeholders = {} },
        { key = camera_network.MSG_NEEDS_POWER, placeholders = {} },
        { key = camera_network.MSG_STATUS, placeholders = { "name", "mac", "parent" } },
        { key = camera_network.MSG_STATUS_OFFLINE, placeholders = { "name", "mac" } },
    }
end

function camera_network.on_unavailable(cb: (string) -> ()): ()
    table.insert(unavailable_listeners, cb)
end

function camera_network.reset(): ()
    table.clear(spawned_cameras)
    table.clear(cameras_by_mac)
    table.clear(watcher_counts)
    table.clear(advertised_mac)
    table.clear(advertised_label)
    table.clear(pending_restores)
end

function camera_network.camera_mac(camera: Handle): string?
    if not camera.alive then
        return nil
    end
    local link = sim.link_state(camera)
    if link == nil or link.mac == "" then
        return nil
    end
    return link.mac
end

function camera_network.camera_label(camera: Handle): string
    local tag = sim.field.get(camera, camera_network.TAG_FIELD)
    if type(tag) == "string" and tag ~= "" then
        return tag
    end
    local name = camera.name
    if type(name) == "string" and name ~= "" then
        return name
    end
    return "security camera"
end

function camera_network.is_deactivated(camera: Handle): boolean
    return sim.field.get(camera, camera_network.DEACTIVATED_FIELD) == true
end

function camera_network.is_feed_live(camera: Handle): boolean
    return camera.alive
        and sim.is_powered(camera)
        and camera.state ~= "panel_open"
        and not camera_network.is_deactivated(camera)
end

function camera_network.resolve_mac(mac: string): Handle?
    local camera = cameras_by_mac[mac]
    if camera ~= nil then
        if camera.alive then
            return camera
        end
        prune_dead_cameras()
    else
        prune_dead_cameras()
    end
    for _, key in sorted_handle_keys(spawned_cameras) do
        local candidate = spawned_cameras[key]
        if candidate ~= nil and candidate.alive then
            local candidate_mac = camera_network.camera_mac(candidate)
            if candidate_mac ~= nil then
                cameras_by_mac[candidate_mac] = candidate
                if candidate_mac == mac then
                    return candidate
                end
            end
        end
    end
    return nil
end

local function update_advertisement(camera: Handle, mac: string?, live: boolean): ()
    local entity_key = tostring(camera)
    local prev_mac = advertised_mac[entity_key]
    if live and mac ~= nil then
        local label = camera_network.camera_label(camera)
        if prev_mac == mac and advertised_label[entity_key] == label then
            return
        end
        sim.link.advertise({
            subject = camera,
            service = camera_network.SERVICE,
            name = label,
        })
        advertised_mac[entity_key] = mac
        advertised_label[entity_key] = label
        return
    end
    if prev_mac ~= nil then
        advertised_mac[entity_key] = nil
        advertised_label[entity_key] = nil
        sim.link.advertise({ subject = camera })
        notify_unavailable(prev_mac)
    end
end

-- Reconcile appearance state, `camera.feed` advertisement, and reconnect tag.
function camera_network.sync_camera(camera: Handle): ()
    if not camera.alive then
        return
    end
    spawned_cameras[tostring(camera)] = camera
    local link = sim.link_state(camera)
    local mac = if link ~= nil and link.mac ~= "" then link.mac else nil
    if mac ~= nil then
        cameras_by_mac[mac] = camera
    end
    local powered = sim.is_powered(camera)
    local current_state = camera.state
    local panel_open = current_state == "panel_open"
    local deactivated = camera_network.is_deactivated(camera)
    local watchers = if mac ~= nil then (watcher_counts[mac] or 0) else 0
    local desired = if panel_open
        then "panel_open"
        elseif not powered then "unpowered"
        elseif deactivated then "offline"
        elseif watchers > 0 then "in_use"
        else "online"
    if current_state ~= desired then
        sim.appearance.set_state({ entity = camera, state = desired })
    end
    local online = link ~= nil and not link.suspended and link.state == "online"
    local live = powered and not panel_open and not deactivated
    update_advertisement(camera, mac, live and online)
    sim.tag.add({ entity = camera, tag = camera_network.RECONNECT_TAG })
end

function camera_network.auto_connect(camera: Handle): boolean
    if not camera.alive or not camera_network.is_feed_live(camera) then
        return false
    end
    return device_networking.auto_connect(camera, nil, true)
end

function camera_network.on_initialized(ev: EntityInitializeDonePayload): ()
    local camera = ev.entity
    if camera == nil or not camera.alive then
        return
    end
    spawned_cameras[tostring(camera)] = camera
    camera_network.sync_camera(camera)
    sim.tag.add({ entity = camera, tag = camera_network.RECONNECT_TAG })
    camera_network.auto_connect(camera)
end

function camera_network.on_changed(ev: StructureChangedPayload): ()
    local camera = ev.structure
    if camera == nil or not camera.alive then
        return
    end
    spawned_cameras[tostring(camera)] = camera
    camera_network.sync_camera(camera)
    sim.tag.add({ entity = camera, tag = camera_network.RECONNECT_TAG })
    camera_network.auto_connect(camera)
end

function camera_network.on_despawn(ev: EntityDespawnDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    prune_dead_cameras()
end

function camera_network.on_sweep_page(ev: SweepPagePayload): ()
    if ev.sweep ~= camera_network.RECONNECT_SWEEP then
        return
    end
    for _, camera in ev.entities do
        if camera.alive then
            camera_network.auto_connect(camera)
            camera_network.sync_camera(camera)
        end
    end
end

function camera_network.on_directory_changed(): ()
    prune_dead_cameras()
    for _, key in sorted_handle_keys(spawned_cameras) do
        local camera = spawned_cameras[key]
        if camera ~= nil and camera.alive then
            camera_network.sync_camera(camera)
            camera_network.auto_connect(camera)
        end
    end
end

-- Visit each live camera advertised across the connected device tree.
function camera_network.visit_cameras(
    subject: Handle,
    known_link: LinkState?,
    visitor: CameraVisitor
): ()
    if not subject.alive then
        return
    end
    local link = if known_link ~= nil then known_link else sim.link_state(subject)
    if link == nil or link.suspended or (link.parent == nil and link.role ~= "root") then
        return
    end
    local seen: { [string]: boolean } = {}
    local cursor = 0
    repeat
        local page = sim.query.link_directory(subject, camera_network.SERVICE, cursor)
        for _, row in page.rows do
            if not seen[row.mac] then
                seen[row.mac] = true
                local camera = camera_network.resolve_mac(row.mac)
                if camera ~= nil and camera_network.is_feed_live(camera) then
                    visitor(row.mac, row.name, camera)
                end
            end
        end
        if page.next == nil then
            break
        end
        cursor = page.next
    until cursor >= MAX_DIRECTORY_CURSOR
end

-- Discover every live camera advertised across the entire connected device tree.
function camera_network.discover_cameras(subject: Handle): { CameraEntry }
    local out: { CameraEntry } = {}
    camera_network.visit_cameras(subject, nil, function(
        mac: string,
        advertised_name: string?,
        camera: Handle
    ): ()
        local label = if advertised_name ~= nil and advertised_name ~= ""
            then advertised_name
            else camera_network.camera_label(camera)
        out[#out + 1] = { mac = mac, name = label, entity = camera }
    end)
    table.sort(out, function(a: CameraEntry, b: CameraEntry)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.mac < b.mac
    end)
    local names: { [string]: number } = {}
    for _, row in out do
        names[row.name] = (names[row.name] or 0) + 1
    end
    for _, row in out do
        if names[row.name] > 1 then
            row.name = row.name .. " [" .. row.mac .. "]"
        end
    end
    return out
end

function camera_network.add_watcher(camera: Handle): ()
    local mac = camera_network.camera_mac(camera)
    if mac == nil then
        return
    end
    local prev = watcher_counts[mac] or 0
    watcher_counts[mac] = prev + 1
    if prev == 0 then
        camera_network.sync_camera(camera)
    end
end

function camera_network.remove_watcher(camera: Handle): ()
    local mac = camera_network.camera_mac(camera)
    if mac == nil then
        return
    end
    local prev = watcher_counts[mac] or 0
    if prev <= 1 then
        watcher_counts[mac] = nil
        if prev == 1 then
            camera_network.sync_camera(camera)
        end
    else
        watcher_counts[mac] = prev - 1
    end
end

function camera_network.on_join_done(ev: LinkJoinDonePayload): ()
    local camera = ev.subject
    if
        camera == nil
        or not camera.alive
        or (camera.base or camera.prototype) ~= camera_network.PROTOTYPE
    then
        return
    end
    local actor = take_restore_actor(camera)
    if actor == nil or ev.result ~= "done" then
        return
    end
    if not camera_network.is_feed_live(camera) then
        return
    end
    local link = sim.link_state(camera)
    if link == nil or link.suspended or link.state ~= "online" then
        return
    end
    research_awards.grant("sec_camera_restore", {
        actor = actor,
        site = camera.tile or ev.at,
        target_key = tostring(camera),
    })
end

function camera_network.on_use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    local camera = ev.subject
    local actor = ev.actor
    local tool = ev.implement
    if tool == nil or not tool.alive then
        return { replaced = false }
    end
    local proto = tool.base or tool.prototype
    if proto == "wirecutters" then
        if camera.state ~= "panel_open" then
            return { replaced = false }
        end
        if not sim.is_powered(camera) then
            sim.message.send({
                recipient = actor,
                message = sim.msg(camera_network.MSG_NEEDS_POWER, {}),
            })
            return true
        end
        local next_deactivated = not camera_network.is_deactivated(camera)
        sim.field.set({
            entity = camera,
            key = camera_network.DEACTIVATED_FIELD,
            value = next_deactivated,
        })
        camera_network.sync_camera(camera)
        if next_deactivated then
            take_restore_actor(camera)
        else
            local link = sim.link_state(camera)
            local already_online = link ~= nil and not link.suspended and link.state == "online"
            if already_online then
                research_awards.grant("sec_camera_restore", {
                    actor = actor,
                    site = camera.tile,
                    target_key = tostring(camera),
                })
            else
                remember_restore_actor(camera, actor)
                camera_network.auto_connect(camera)
            end
        end
        sim.message.send({
            recipient = actor,
            message = sim.msg(
                if next_deactivated
                    then camera_network.MSG_DEACTIVATED
                    else camera_network.MSG_REACTIVATED,
                {}
            ),
        })
        return true
    elseif proto == "multitool" then
        local queued = camera_network.auto_connect(camera)
        if queued then
            remember_restore_actor(camera, actor)
        end
        camera_network.sync_camera(camera)
        local mac = camera_network.camera_mac(camera) or "none"
        local label = camera_network.camera_label(camera)
        local link = sim.link_state(camera)
        local parent = if link ~= nil and link.parent ~= nil then link.parent else nil
        if parent ~= nil then
            sim.message.send({
                recipient = actor,
                message = sim.msg(camera_network.MSG_STATUS, {
                    name = label,
                    mac = mac,
                    parent = parent,
                }),
            })
        else
            sim.message.send({
                recipient = actor,
                message = sim.msg(camera_network.MSG_STATUS_OFFLINE, {
                    name = label,
                    mac = mac,
                }),
            })
        end
        return true
    end
    return { replaced = false }
end

return camera_network
