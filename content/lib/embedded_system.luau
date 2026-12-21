-- Shareable registry and interaction flow for embedded systems and their
-- downloadable laptop `.app` files. Clicking a held powered laptop onto an
-- embedded console or directly onto an embedded-capable controlled device
-- authenticates the operator and writes a real `.app` file into the laptop.

local action_rules = require("@lib/action_rules")
local connected_clients = require("@lib/connected_clients")
local laptop_apps = require("@lib/laptop_apps")

local embedded_system = {}

export type AppSpec = {
    app_id: string,
    filename: string,
    service: string,
    access_realm: string?,
    access_permission: string?,
    title_key: string,
    sprite: string,
    channel: string,
    target_prototypes: { string },
    target_mac_of: ((Handle) -> string?)?,
    reauthorize_target: ((Handle, string) -> ())?,
    open_app: (Handle, Handle, laptop_apps.AppManifest) -> (),
    on_act: ((InteractionActPayload) -> boolean | { replaced: boolean })?,
    on_reply: ((LinkServiceReplyPayload) -> ())?,
    on_close: ((Handle, Handle?) -> ())?,
    on_close_all: ((Handle, Handle?) -> ())?,
    on_session_sync: ((Handle) -> ())?,
    on_desktop_act: ((Handle, Handle, string, string?) -> boolean)?,
}

type PendingDownload = {
    laptop: Handle,
    target: Handle,
    actor: Handle,
    spec: AppSpec,
}

-- Static prototype list for prototype-sandbox action selectors (separate from
-- the handler-time registry populated by roster files).
embedded_system.TARGET_PROTOTYPES = table.freeze({
    "turbine_computer",
    "core_rotor",
    "steam_core",
    "android",
    "android_shell",
    "security_camera_console",
})

local MESSAGE_PREFIX = "lunatic/tfs:lib.embedded_system."
local MSG_ACCESS_DENIED = MESSAGE_PREFIX .. "access_denied"
local MSG_DOWNLOADED = MESSAGE_PREFIX .. "downloaded"
local MSG_DOWNLOAD_FAILED = MESSAGE_PREFIX .. "download_failed"
local MSG_UNKNOWN_APP = MESSAGE_PREFIX .. "unknown_app"
local MSG_APP_NOT_FOUND = MESSAGE_PREFIX .. "app_not_found"

local apps_by_id: { [string]: AppSpec } = {}
local app_order: { string } = {}
local apps_by_prototype: { [string]: AppSpec } = {}
local apps_by_channel: { [string]: AppSpec } = {}
local apps_by_service: { [string]: AppSpec } = {}
local pending_downloads: { [number]: PendingDownload } = {}
local next_download_token = 0
local messages_defined = false

local function prototype_of(entity: Handle): string?
    local proto = entity.base or entity.prototype
    if proto ~= nil then
        return proto
    end
    local body = sim.body.read(entity)
    if body ~= nil then
        return body.plan
    end
    return nil
end

local function notify(actor: Handle, key: string, args: { [string]: boolean | number | string | Quantity }?): ()
    if actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, args or {}) })
    end
end

-- Prototype-safe target selector matching every embedded-app download target.
function embedded_system.target_selector(): action_rules.Selector
    local branches: { action_rules.Selector } = {}
    for _, proto in embedded_system.TARGET_PROTOTYPES do
        branches[#branches + 1] = action_rules.fact("target.proto", proto)
    end
    return { any = branches }
end

-- Define shared embedded-system messages once from a roster file.
function embedded_system.register_messages(): ()
    if messages_defined then
        return
    end
    messages_defined = true
    sim.define("message", MSG_ACCESS_DENIED, { placeholders = {} })
    sim.define("message", MSG_DOWNLOADED, { placeholders = { "app" } })
    sim.define("message", MSG_DOWNLOAD_FAILED, { placeholders = {} })
    sim.define("message", MSG_UNKNOWN_APP, { placeholders = {} })
    sim.define("message", MSG_APP_NOT_FOUND, { placeholders = {} })
end

-- Register one embedded system app definition for download, launch, and routing.
function embedded_system.register_app(spec: AppSpec): ()
    if apps_by_id[spec.app_id] == nil then
        app_order[#app_order + 1] = spec.app_id
    end
    apps_by_id[spec.app_id] = spec
    apps_by_channel[spec.channel] = spec
    apps_by_service[spec.service] = spec
    for _, proto in spec.target_prototypes do
        apps_by_prototype[proto] = spec
    end
end

function embedded_system.app_of(app_id: string): AppSpec?
    return apps_by_id[app_id]
end

function embedded_system.app_for_target(target: Handle?): AppSpec?
    if target == nil or not target.alive then
        return nil
    end
    local proto = prototype_of(target)
    return if proto ~= nil then apps_by_prototype[proto] else nil
end

function embedded_system.meta_of(app_id: string): laptop_apps.AppMeta?
    local spec = apps_by_id[app_id]
    if spec == nil then
        return nil
    end
    return {
        label_key = spec.title_key,
        sprite = spec.sprite,
    }
end

-- Whether `actor` (via carried access, card in `laptop`, or silicon status)
-- satisfies `spec`'s required access permission.
function embedded_system.has_access(actor: Handle, laptop: Handle, spec: AppSpec): boolean
    local realm = spec.access_realm
    local permission = spec.access_permission
    if realm == nil or permission == nil then
        return true
    end
    if connected_clients.actor_is_silicon(actor) then
        return true
    end
    local requirement = realm .. "." .. permission
    if sim.access.check({ actor = actor, requires = requirement }).allowed then
        return true
    end
    local card = if laptop.alive then laptop:item_slot("card") else nil
    if card ~= nil and card.alive then
        local card_set = sim.access.held(card, realm)
        if sim.access.check({ set = card_set, requires = requirement }).allowed then
            return true
        end
    end
    return false
end

-- Clear ephemeral download tracking on round bootstrap.
function embedded_system.reset(): ()
    table.clear(pending_downloads)
    next_download_token = 0
    laptop_apps.reset()
end

-- Whether `laptop` still has `spec`'s `.app` file installed and `actor` still
-- holds access to operate it remotely.
function embedded_system.check_remote_session(
    laptop: Handle,
    actor: Handle,
    spec: AppSpec
): (boolean, string?)
    if not laptop.alive or laptop.state ~= "on" then
        return false, nil
    end
    if not laptop_apps.has_app(laptop, spec.app_id) then
        return false, MSG_APP_NOT_FOUND
    end
    if not embedded_system.has_access(actor, laptop, spec) then
        return false, MSG_ACCESS_DENIED
    end
    return true, nil
end

-- Channel-keyed wrapper over `check_remote_session` for app modules.
function embedded_system.check_remote_channel(
    laptop: Handle,
    actor: Handle,
    channel: string
): (boolean, string?)
    local spec = apps_by_channel[channel]
    if spec == nil then
        return false, nil
    end
    return embedded_system.check_remote_session(laptop, actor, spec)
end

-- Handle clicking a held `laptop` onto `target`. Returns true if `target` is
-- an embedded-app source (even when refused), or false to let other laptop
-- interactions (such as contact programming) run.
function embedded_system.try_download_app(
    laptop: Handle,
    target: Handle?,
    actor: Handle
): boolean
    local spec = embedded_system.app_for_target(target)
    if spec == nil or target == nil then
        return false
    end
    if laptop.state == "closed" then
        notify(actor, "lunatic/tfs:entity.laptop.lid_closed")
        return true
    end
    if laptop.state ~= "on" then
        notify(actor, "lunatic/tfs:entity.laptop.powered_off")
        return true
    end
    if not sim.is_powered(target) then
        notify(actor, "lunatic/tfs:entity.laptop.contact_unpowered")
        return true
    end
    if not embedded_system.has_access(actor, laptop, spec) then
        notify(actor, MSG_ACCESS_DENIED)
        return true
    end
    next_download_token += 1
    local token = next_download_token
    pending_downloads[token] = {
        laptop = laptop,
        target = target,
        actor = actor,
        spec = spec,
    }
    local target_mac = if spec.target_mac_of ~= nil then spec.target_mac_of(target) else nil
    local refusal = laptop_apps.write_app(laptop, spec.filename, {
        app = spec.app_id,
        service = spec.service,
        target_mac = target_mac,
        label_key = spec.title_key,
    }, actor, token)
    if refusal ~= nil then
        pending_downloads[token] = nil
        notify(actor, MSG_DOWNLOAD_FAILED)
        return true
    end
    return true
end

-- Settle a pending `.app` download only after `documents.write.done` confirms it.
function embedded_system.on_write_done(ev: DocumentsWriteDonePayload): ()
    local token = ev.token
    if type(token) ~= "number" then
        return
    end
    local pending = pending_downloads[token]
    if pending == nil then
        return
    end
    pending_downloads[token] = nil
    if ev.result ~= "done" then
        notify(pending.actor, MSG_DOWNLOAD_FAILED)
        return
    end
    local spec = pending.spec
    if spec.reauthorize_target ~= nil and pending.laptop.alive and pending.target.alive then
        local link = sim.link_state(pending.laptop)
        if link ~= nil then
            spec.reauthorize_target(pending.target, link.mac)
        end
    end
    notify(pending.actor, MSG_DOWNLOADED, { app = spec.filename .. "." .. laptop_apps.EXT })
end

-- Launch an installed `.app` file (by FileStore UID) from `laptop`.
function embedded_system.launch(laptop: Handle, actor: Handle, uid: number): boolean
    if laptop.state == "closed" then
        notify(actor, "lunatic/tfs:entity.laptop.lid_closed")
        return true
    end
    if laptop.state ~= "on" then
        notify(actor, "lunatic/tfs:entity.laptop.powered_off")
        return true
    end
    local manifest = laptop_apps.read_manifest(laptop, uid)
    if manifest == nil then
        notify(actor, MSG_APP_NOT_FOUND)
        return true
    end
    local spec = apps_by_id[manifest.app]
    if spec == nil then
        notify(actor, MSG_UNKNOWN_APP)
        return true
    end
    if not embedded_system.has_access(actor, laptop, spec) then
        notify(actor, MSG_ACCESS_DENIED)
        return true
    end
    spec.open_app(laptop, actor, manifest)
    return true
end

-- Route a remote app window's `interaction.act` on `laptop` by channel,
-- re-verifying installed `.app` presence and access on every action.
function embedded_system.on_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    local channel = ev.channel
    if channel == nil then
        return { replaced = false }
    end
    local spec = apps_by_channel[channel]
    if spec == nil or spec.on_act == nil then
        return { replaced = false }
    end
    local laptop = ev.subject
    local allowed, refusal_key = embedded_system.check_remote_session(laptop, ev.actor, spec)
    if not allowed then
        ui.close_all({ owner = laptop, viewer = ev.actor, channel = channel })
        if spec.on_close ~= nil then
            spec.on_close(laptop, ev.actor)
        end
        if refusal_key ~= nil then
            notify(ev.actor, refusal_key)
        end
        return true
    end
    return spec.on_act(ev)
end

-- Route a `link.service.reply` on `laptop` to the matching app handler.
function embedded_system.on_reply(ev: LinkServiceReplyPayload): ()
    local spec = apps_by_service[ev.service]
    if spec ~= nil and spec.on_reply ~= nil then
        spec.on_reply(ev)
    end
end

-- Re-verify open remote app sessions on `laptop` after card or file changes.
function embedded_system.sync_sessions(laptop: Handle): ()
    if not laptop.alive or laptop.state ~= "on" then
        embedded_system.close_all(laptop)
        return
    end
    for _, app_id in app_order do
        local spec = apps_by_id[app_id]
        if spec ~= nil and spec.on_session_sync ~= nil then
            spec.on_session_sync(laptop)
        end
    end
end

-- Route a desktop `interaction.act` on `laptop` to any registered app handling it.
function embedded_system.on_desktop_act(
    laptop: Handle,
    actor: Handle,
    action: string,
    value: string?
): boolean
    for _, app_id in app_order do
        local spec = apps_by_id[app_id]
        if spec ~= nil and spec.on_desktop_act ~= nil then
            if spec.on_desktop_act(laptop, actor, action, value) then
                return true
            end
        end
    end
    return false
end

-- Close all open remote app windows owned by `laptop` (e.g. on power off).
function embedded_system.close_all(laptop: Handle, actor: Handle?): ()
    for _, app_id in app_order do
        local spec = apps_by_id[app_id]
        if spec ~= nil then
            ui.close_all({ owner = laptop, channel = spec.channel })
            if spec.on_close ~= nil then
                spec.on_close(laptop, nil)
            end
            if spec.on_close_all ~= nil then
                spec.on_close_all(laptop, actor)
            end
        end
    end
end

return embedded_system
