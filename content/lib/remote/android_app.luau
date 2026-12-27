-- Laptop `android.app` integration: downloads an `android.app` targeting an
-- android shell, starts/stops interactive remote control through
-- `sim.control.remote_start` / `remote_stop`, and tracks active-app state on
-- the laptop via server-only entity fields.

local android_shell = require("@lib/remote/android_shell")
local embedded_system = require("@lib/embedded_system")
local laptop_apps = require("@lib/laptop_apps")

local android_app = {}

export type ActiveAppView = {
    app: string,
    camera_key: string,
    target_id: string,
    target_name: string,
}

android_app.APP_ID = "android"
android_app.FILENAME = "android"
android_app.SERVICE = "android_control"
android_app.CHANNEL = "app.android"
android_app.SPRITE = "android_app"
android_app.TITLE_KEY = "lunatic/tfs:ui.app.android"
android_app.ACTIVE_APP_FIELD = "lunatic/tfs:laptop_active_app"
android_app.TARGET_ID_FIELD = "lunatic/tfs:laptop_remote_target_id"
android_app.TARGET_NAME_FIELD = "lunatic/tfs:laptop_remote_target_name"
android_app.OWNER_FIELD = "lunatic/tfs:laptop_remote_owner"

local CAMERA_KEY_PREFIX = "android_"
local MAX_CAMERA_KEY_BYTES = 32
local MSG_DISCONNECTED = "lunatic/tfs:lib.android_app.disconnected"
local MSG_LINK_REFUSED = "lunatic/tfs:lib.android_app.link_refused"
local MSG_SHELL_OFFLINE = "lunatic/tfs:lib.android_app.shell_offline"
local MAX_FIELD_BYTES = 64
local MAX_LABEL_BYTES = 128

local TARGET_PROTOTYPES = table.freeze({ "android", "android_shell" })
local ACTIVE_FIELD_KEYS = table.freeze({
    android_app.ACTIVE_APP_FIELD,
    android_app.TARGET_ID_FIELD,
    android_app.TARGET_NAME_FIELD,
    android_app.OWNER_FIELD,
})

local registered = false
local refresh_callback: ((Handle) -> ())? = nil
local active_laptop_by_player: { [string]: EntityRef } = {}
local active_player_by_laptop: { [string]: Player } = {}
local active_view_by_laptop: { [string]: ActiveAppView } = {}
local active_owner_by_laptop: { [string]: string } = {}
local cleared_by_laptop: { [string]: boolean } = {}
-- Players whose own new launch ends the android session they had.
local relaunched: { [string]: boolean } = {}

local function notify(actor: Handle, key: string, args: { [string]: boolean | number | string | Quantity }?): ()
    if actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, args or {}) })
    end
end

local function camera_key_for(target_id: string): string
    local clean_id = string.gsub(target_id, "[^A-Za-z0-9_-]", "_")
    if clean_id == "" then
        return ""
    end
    local max_suffix = MAX_CAMERA_KEY_BYTES - #CAMERA_KEY_PREFIX
    if #clean_id > max_suffix then
        clean_id = string.sub(clean_id, 1, max_suffix)
    end
    return CAMERA_KEY_PREFIX .. clean_id
end

local function sanitize_label(raw: string): string
    local stripped = string.gsub(raw, "%c", "")
    if #stripped <= MAX_LABEL_BYTES then
        return stripped
    end
    local next_byte = string.byte(stripped, MAX_LABEL_BYTES + 1)
    if next_byte == nil or next_byte < 128 or next_byte >= 192 then
        return string.sub(stripped, 1, MAX_LABEL_BYTES)
    end
    local cut = MAX_LABEL_BYTES
    while cut > 0 do
        local byte = string.byte(stripped, cut)
        if byte == nil or byte < 128 or byte >= 192 then
            break
        end
        cut -= 1
    end
    if cut > 0 then
        local lead = string.byte(stripped, cut)
        if lead ~= nil and lead >= 192 then
            cut -= 1
        end
    end
    return string.sub(stripped, 1, cut)
end

local function owner_key_of(laptop: Handle): string?
    if not laptop.alive then
        return nil
    end
    local laptop_key = tostring(laptop)
    local cached = active_owner_by_laptop[laptop_key]
    if cached ~= nil then
        return cached
    end
    if cleared_by_laptop[laptop_key] then
        return nil
    end
    local raw: unknown = sim.field.get(laptop, android_app.OWNER_FIELD)
    if type(raw) == "string" and raw ~= "" then
        return raw
    end
    return nil
end

local function set_active_fields(
    laptop: Handle,
    target_id: string,
    target_name: string,
    owner_key: string
): ()
    if not laptop.alive then
        return
    end
    local laptop_key = tostring(laptop)
    active_view_by_laptop[laptop_key] = {
        app = android_app.APP_ID,
        camera_key = camera_key_for(target_id),
        target_id = target_id,
        target_name = target_name,
    }
    active_owner_by_laptop[laptop_key] = owner_key
    cleared_by_laptop[laptop_key] = nil
    sim.field.set({ entity = laptop, key = android_app.ACTIVE_APP_FIELD, value = android_app.APP_ID })
    sim.field.set({ entity = laptop, key = android_app.TARGET_ID_FIELD, value = target_id })
    sim.field.set({ entity = laptop, key = android_app.TARGET_NAME_FIELD, value = target_name })
    sim.field.set({ entity = laptop, key = android_app.OWNER_FIELD, value = owner_key })
end

local function clear_active_fields(laptop: Handle): ()
    local laptop_key = tostring(laptop)
    active_view_by_laptop[laptop_key] = nil
    active_owner_by_laptop[laptop_key] = nil
    cleared_by_laptop[laptop_key] = true
    if not laptop.alive then
        return
    end
    for _, key in ACTIVE_FIELD_KEYS do
        sim.field.clear({ entity = laptop, key = key })
    end
end

local function refresh_laptop(laptop: Handle): ()
    local cb = refresh_callback
    if cb ~= nil and laptop.alive then
        cb(laptop)
    end
end

local function clear_tracking_for_laptop(laptop: Handle, player: Player?): ()
    local laptop_key = tostring(laptop)
    local known = player or active_player_by_laptop[laptop_key]
    active_player_by_laptop[laptop_key] = nil
    if known ~= nil then
        local held_ref = active_laptop_by_player[known.key]
        if held_ref ~= nil then
            local held = sim.resolve(held_ref)
            if held == nil or not held.alive or tostring(held) == laptop_key then
                active_laptop_by_player[known.key] = nil
            end
        end
    end
end

local function target_is_offline(target: Handle): boolean
    local snapshot = sim.body.read(target)
    if snapshot == nil then
        return true
    end
    for _, threshold in snapshot.thresholds do
        if threshold == "dead" or threshold == "undone" then
            return true
        end
    end
    return false
end

local function open_app(laptop: Handle, actor: Handle, manifest: laptop_apps.AppManifest): ()
    local target_id = manifest.target_mac
    if target_id == nil or target_id == "" then
        notify(actor, MSG_SHELL_OFFLINE)
        return
    end
    local camera_key = camera_key_for(target_id)
    if camera_key == "" then
        notify(actor, MSG_SHELL_OFFLINE)
        return
    end
    local target = android_shell.resolve(target_id)
    if target == nil or not target.alive or target_is_offline(target) then
        notify(actor, MSG_SHELL_OFFLINE)
        return
    end
    local mind = actor.mind
    local participant = if mind ~= nil then mind.player else nil
    if participant == nil then
        notify(actor, MSG_LINK_REFUSED)
        return
    end
    local laptop_key = tostring(laptop)
    local tracked_owner = active_player_by_laptop[laptop_key]
    local field_owner = owner_key_of(laptop)
    if
        (tracked_owner ~= nil and tracked_owner.key ~= participant.key)
        or (field_owner ~= nil and field_owner ~= participant.key)
    then
        notify(actor, MSG_LINK_REFUSED)
        return
    end
    local raw_name = target.name
    local label = sanitize_label(if raw_name ~= nil and raw_name ~= "" then raw_name else target_id)
    if label == "" then
        label = target_id
    end
    local prev_ref = active_laptop_by_player[participant.key]
    local refusal = sim.control.remote_start({
        participant = participant,
        target = target,
        key = camera_key,
        label = label,
        custody_anchor = laptop,
        custody_channel = "",
    })
    if refusal ~= nil then
        if
            refusal == "target_inert"
            or refusal == "target_not_body"
            or refusal == "target_unplaced"
        then
            notify(actor, MSG_SHELL_OFFLINE)
        else
            notify(actor, MSG_LINK_REFUSED)
        end
        return
    end
    if prev_ref ~= nil then
        relaunched[participant.key] = true
        local prev = sim.resolve(prev_ref)
        if prev ~= nil and prev.alive then
            local prev_key = tostring(prev)
            if prev_key ~= laptop_key then
                local prev_owner = active_player_by_laptop[prev_key]
                if prev_owner == nil or prev_owner.key == participant.key then
                    active_player_by_laptop[prev_key] = nil
                    clear_active_fields(prev)
                    refresh_laptop(prev)
                end
            end
        end
    end
    set_active_fields(laptop, target_id, label, participant.key)
    active_laptop_by_player[participant.key] = laptop:ref()
    active_player_by_laptop[laptop_key] = participant
end

local function on_remote_ended(ev: ControlRemoteEndedPayload): ()
    if string.sub(ev.key, 1, #CAMERA_KEY_PREFIX) ~= CAMERA_KEY_PREFIX then
        return
    end
    local player_key = ev.participant.key
    local by_launch = relaunched[player_key]
    relaunched[player_key] = nil
    -- `open_app` has moved the tracking already. Any other session that takes
    -- over, such as a cockpit, leaves the laptop to be released here.
    if by_launch and ev.reason == "replaced" then
        return
    end
    local ref = active_laptop_by_player[player_key]
    if ref == nil then
        return
    end
    local laptop = sim.resolve(ref)
    if laptop == nil or not laptop.alive then
        active_laptop_by_player[player_key] = nil
        return
    end
    local laptop_key = tostring(laptop)
    local active = android_app.active_view(laptop)
    if active == nil or active.camera_key ~= ev.key then
        return
    end
    local tracked_owner = active_player_by_laptop[laptop_key]
    local field_owner = owner_key_of(laptop)
    if tracked_owner ~= nil and tracked_owner.key ~= player_key then
        return
    end
    if field_owner ~= nil and field_owner ~= player_key then
        return
    end
    if tracked_owner == nil and field_owner == nil then
        return
    end
    if ev.target ~= nil then
        local ended_id = android_shell.id_of(ev.target)
        if ended_id ~= nil and ended_id ~= active.target_id then
            return
        end
    end
    clear_tracking_for_laptop(laptop, ev.participant)
    clear_active_fields(laptop)
    refresh_laptop(laptop)
end

local function on_desktop_act(
    laptop: Handle,
    actor: Handle,
    action: string,
    _value: string?
): boolean
    if action ~= "close_app" then
        return false
    end
    android_app.close_app(laptop, actor)
    return true
end

-- Register a callback invoked whenever remote-session end requires a desktop refresh.
function android_app.set_refresh(cb: (Handle) -> ()): ()
    refresh_callback = cb
end

-- Read the laptop's active android remote-control view, or nil when inactive.
function android_app.active_view(laptop: Handle): ActiveAppView?
    if not laptop.alive then
        return nil
    end
    local laptop_key = tostring(laptop)
    local cached = active_view_by_laptop[laptop_key]
    if cached ~= nil then
        return {
            app = cached.app,
            camera_key = cached.camera_key,
            target_id = cached.target_id,
            target_name = cached.target_name,
        }
    end
    if cleared_by_laptop[laptop_key] then
        return nil
    end
    local fields = sim.field.read(laptop, ACTIVE_FIELD_KEYS)
    if fields[android_app.ACTIVE_APP_FIELD] ~= android_app.APP_ID then
        return nil
    end
    local raw_id: unknown = fields[android_app.TARGET_ID_FIELD]
    local raw_name: unknown = fields[android_app.TARGET_NAME_FIELD]
    local target_id = if type(raw_id) == "string" then raw_id else ""
    return {
        app = android_app.APP_ID,
        camera_key = camera_key_for(target_id),
        target_id = target_id,
        target_name = if type(raw_name) == "string" then raw_name else "",
    }
end

-- Stop any active remote-control session owned by `laptop` and clear its view.
-- If `actor` is another participant, closing the laptop window ends the session
-- via custody loss instead of issuing a cross-participant `remote_stop`.
function android_app.stop_for_laptop(laptop: Handle, actor: Handle?): ()
    local active = android_app.active_view(laptop)
    local camera_key = if active ~= nil and active.camera_key ~= "" then active.camera_key else nil
    local controller = active_player_by_laptop[tostring(laptop)]
    if controller ~= nil then
        local mind = if actor ~= nil and actor.alive then actor.mind else nil
        local actor_player = if mind ~= nil then mind.player else nil
        if actor == nil or (actor_player ~= nil and actor_player.key == controller.key) then
            sim.control.remote_stop({ participant = controller, key = camera_key })
        elseif laptop.alive then
            ui.close_all({ owner = laptop })
        end
        clear_tracking_for_laptop(laptop, controller)
    end
    clear_active_fields(laptop)
end

-- Disconnect the active android session from `laptop` on behalf of `actor`.
function android_app.close_app(laptop: Handle, actor: Handle): ()
    local active = android_app.active_view(laptop)
    local controller = active_player_by_laptop[tostring(laptop)]
    local field_owner = owner_key_of(laptop)
    local mind = if actor.alive then actor.mind else nil
    local actor_player = if mind ~= nil then mind.player else nil
    local owner_key = if controller ~= nil then controller.key else field_owner
    if owner_key ~= nil and (actor_player == nil or actor_player.key ~= owner_key) then
        notify(actor, MSG_LINK_REFUSED)
        return
    end
    local camera_key = if active ~= nil and active.camera_key ~= "" then active.camera_key else nil
    android_app.stop_for_laptop(laptop, actor)
    if controller == nil and active ~= nil and actor_player ~= nil then
        sim.control.remote_stop({ participant = actor_player, key = camera_key })
    end
    if active ~= nil then
        local label = if active.target_name ~= "" then active.target_name else active.target_id
        notify(actor, MSG_DISCONNECTED, { target = label })
    end
end

-- Declare entity fields, messages, AppSpec, and the remote-end watcher once.
function android_app.register(): ()
    if registered then
        return
    end
    registered = true
    embedded_system.register_messages()
    sim.define("entity_field", android_app.ACTIVE_APP_FIELD, {
        schema = { kind = "str", max_bytes = MAX_FIELD_BYTES },
        replicate = "server",
    })
    sim.define("entity_field", android_app.TARGET_ID_FIELD, {
        schema = { kind = "str", max_bytes = MAX_FIELD_BYTES },
        replicate = "server",
    })
    sim.define("entity_field", android_app.TARGET_NAME_FIELD, {
        schema = { kind = "str", max_bytes = MAX_LABEL_BYTES },
        replicate = "server",
    })
    sim.define("entity_field", android_app.OWNER_FIELD, {
        schema = { kind = "str", max_bytes = MAX_FIELD_BYTES },
        replicate = "server",
    })
    sim.define("message", MSG_DISCONNECTED, { placeholders = { "target" } })
    sim.define("message", MSG_LINK_REFUSED, { placeholders = {} })
    sim.define("message", MSG_SHELL_OFFLINE, { placeholders = {} })
    embedded_system.register_app({
        app_id = android_app.APP_ID,
        filename = android_app.FILENAME,
        service = android_app.SERVICE,
        title_key = android_app.TITLE_KEY,
        sprite = android_app.SPRITE,
        channel = android_app.CHANNEL,
        target_prototypes = TARGET_PROTOTYPES,
        target_mac_of = android_shell.ensure_id,
        open_app = open_app,
        on_close_all = android_app.stop_for_laptop,
        on_desktop_act = on_desktop_act,
    })
    sim.handle("control.remote.ended", { kind = "react" }, on_remote_ended)
end

return android_app
