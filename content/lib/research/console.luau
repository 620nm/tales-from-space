-- Station research console: checks power and departmental/science access,
-- locates the live `research_core` on its own `sim.query.link_tree` network,
-- opens the `research_console` UI with `unlock_feed`, and routes RD unlocks
-- over the addressed `research.core` service.
local ai_tree = require("@lib/research/ai_tree")
local core = require("@lib/research/core")
local palette = require("@lib/colors/palette")
local queue = require("@lib/research/queue")
local tree = require("@lib/research/tree")
local tuning = require("@lib/research/tuning")
local ui_label = require("@lib/ui_label")

local console = {}

export type ViewMode = "station" | "ai_inspector"

export type ConsoleLabels = {
    read refresh: ui_label.PackLabel,
    read unlock: ui_label.PackLabel,
}

export type ConsoleView = {
    read kind: string,
    read title: ui_label.PackLabel,
    read powered: boolean,
    read network_online: boolean,
    read connected: boolean,
    read can_unlock: boolean,
    read disk_loaded: boolean,
    read can_manage_queue: boolean,
    read rd_present: boolean,
    read requestable_depts: { tuning.DepartmentKey },
    read queue: { queue.QueueEntryView },
    read core_mac: string?,
    read core_name: string?,
    read view_mode: ViewMode,
    read ai_present: boolean,
    read ai_mac: string?,
    read tree_id: string,
    read perspective: string,
    read palette: { [string]: string },
    read status: ui_label.PackLabel,
    read refusal: string?,
    read refusal_label: ui_label.PackLabel?,
    read labels: ConsoleLabels,
}

type ReaderEntry = {
    viewer: Handle,
    view_mode: ViewMode,
    refusal: string?,
}

type ConsoleWatch = {
    machine: Handle,
    readers: { ReaderEntry },
    pending_actor: Handle?,
    pending_op: core.OpKind?,
    pending_node: string?,
    pending_core_mac: string?,
    pending_since: number,
}

console.PROTOTYPE = tuning.CONSOLE_PROTOTYPE
console.CHANNEL = tuning.CONSOLE_CHANNEL
console.PRESENTATION = tuning.CONSOLE_PRESENTATION
console.ACTIONS = tuning.CONSOLE_ACTIONS

local LAYER_OFF_BY_FACING: { [string]: string } = {
    south = "research_console_off",
    north = "research_console_off_n",
    east = "research_console_off_e",
    west = "research_console_off_w",
}
table.freeze(LAYER_OFF_BY_FACING)
local DEFAULT_CORE_NAME = "research core"

local VIEW_REQUIREMENT: AccessRequirementSpec = {
    any = tuning.VIEW_ACCESS,
}

local CONSOLE_LABELS: ConsoleLabels = {
    refresh = ui_label.pack(tuning.CONSOLE_KEYS.refresh),
    unlock = ui_label.pack(tuning.CONSOLE_KEYS.unlock),
}
table.freeze(CONSOLE_LABELS)

local TITLE_LABEL = ui_label.pack(tuning.CONSOLE_KEYS.title)
local STATUS_ONLINE_LABEL = ui_label.pack(tuning.CONSOLE_KEYS.status_online)
local STATUS_OFFLINE_LABEL = ui_label.pack(tuning.CONSOLE_KEYS.status_offline)
local STATUS_UNPOWERED_LABEL = ui_label.pack(tuning.CONSOLE_KEYS.status_unpowered)

-- Deterministic insertion-ordered open-console watches (never keyed by Handle).
local watches: { ConsoleWatch } = {}
local global_handlers_installed = false

local function is_console(entity: Handle?): boolean
    return entity ~= nil
        and entity.alive
        and (entity.base or entity.prototype) == tuning.CONSOLE_PROTOTYPE
end

local function is_online_link(state: LinkState?): boolean
    if state == nil or state.suspended or state.state ~= "online" then
        return false
    end
    if state.role == "endpoint" and state.parent == nil then
        return false
    end
    return true
end

local function can_view(actor: Handle): boolean
    if not actor.alive or queue.is_silicon(actor) then
        return false
    end
    return sim.access.check({ actor = actor, requires = VIEW_REQUIREMENT }).allowed
end

local function can_unlock(actor: Handle): boolean
    if not actor.alive or queue.is_silicon(actor) then
        return false
    end
    return sim.access.check({ actor = actor, requires = tuning.RD_ACCESS }).allowed
end

local function notify(actor: Handle?, key: string): ()
    if actor ~= nil and actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    end
end

local function refusal_key_for(reason: string?): string
    if reason ~= nil then
        local mapped = tuning.REFUSAL_KEYS[reason]
        if mapped ~= nil then
            return mapped
        end
    end
    return tuning.REFUSAL_KEYS.unreachable
end

local function sync_appearance(machine: Handle): ()
    if not machine.alive then
        return
    end
    if sim.is_powered(machine) then
        sim.appearance.set_layers({ subject = machine, layers = {} })
    else
        local facing = machine.facing or "south"
        local layer = LAYER_OFF_BY_FACING[facing] or "research_console_off"
        sim.appearance.set_layers({ subject = machine, layers = { layer } })
    end
end

local function find_watch(machine: Handle): (ConsoleWatch?, number?)
    for idx = 1, #watches do
        if watches[idx].machine == machine then
            return watches[idx], idx
        end
    end
    return nil, nil
end

local function ensure_watch(machine: Handle): ConsoleWatch
    local existing = find_watch(machine)
    if existing ~= nil then
        return existing
    end
    local created: ConsoleWatch = {
        machine = machine,
        readers = {},
        pending_actor = nil,
        pending_op = nil,
        pending_node = nil,
        pending_core_mac = nil,
        pending_since = 0,
    }
    watches[#watches + 1] = created
    return created
end

local function drop_watch(index: number): ()
    for shift = index, #watches - 1 do
        watches[shift] = watches[shift + 1]
    end
    watches[#watches] = nil
end

local function find_reader(watch: ConsoleWatch, viewer: Handle): (ReaderEntry?, number?)
    for idx = 1, #watch.readers do
        if watch.readers[idx].viewer == viewer then
            return watch.readers[idx], idx
        end
    end
    return nil, nil
end

local function ensure_reader(watch: ConsoleWatch, viewer: Handle): ReaderEntry
    local existing = find_reader(watch, viewer)
    if existing ~= nil then
        return existing
    end
    local created: ReaderEntry = {
        viewer = viewer,
        view_mode = "station",
        refusal = nil,
    }
    watch.readers[#watch.readers + 1] = created
    return created
end

local function drop_reader(watch: ConsoleWatch, index: number): ()
    for shift = index, #watch.readers - 1 do
        watch.readers[shift] = watch.readers[shift + 1]
    end
    watch.readers[#watch.readers] = nil
end

local function clear_pending(watch: ConsoleWatch): ()
    watch.pending_actor = nil
    watch.pending_op = nil
    watch.pending_node = nil
    watch.pending_core_mac = nil
    watch.pending_since = 0
end

local function split_colon(raw: string): (string, string?)
    local sep = string.find(raw, ":", 1, true)
    if sep == nil then
        return raw, nil
    end
    return string.sub(raw, 1, sep - 1), string.sub(raw, sep + 1)
end

local function parse_positive_int(raw: string): number?
    if raw == "" or string.find(raw, "^%d+$") == nil then
        return nil
    end
    local num = tonumber(raw)
    if num == nil or num ~= num or num < 1 or num >= math.huge or num % 1 ~= 0 then
        return nil
    end
    return num
end

local function build_view(
    _machine: Handle,
    viewer: Handle,
    powered: boolean,
    network_online: boolean,
    target_core: Handle?,
    core_mac: string?,
    view_mode: ViewMode,
    ai_present: boolean,
    ai_mac: string?,
    refusal: string?
): ConsoleView
    local connected = powered and network_online and target_core ~= nil
    local viewer_can_unlock = can_unlock(viewer)
    local effective_mode: ViewMode = if view_mode == "ai_inspector" and viewer_can_unlock and ai_present
        then "ai_inspector"
        else "station"
    local status_label = if not powered
        then STATUS_UNPOWERED_LABEL
        elseif connected then STATUS_ONLINE_LABEL
        else STATUS_OFFLINE_LABEL
    return {
        kind = tuning.CONSOLE_VIEW_KIND,
        title = TITLE_LABEL,
        powered = powered,
        network_online = network_online,
        connected = connected,
        can_unlock = viewer_can_unlock,
        disk_loaded = connected and target_core ~= nil and core.has_disk(target_core),
        can_manage_queue = queue.can_manage(viewer),
        rd_present = queue.rd_present(),
        requestable_depts = queue.requestable_depts(viewer),
        queue = if connected and target_core ~= nil
            then queue.view_entries(target_core)
            else {},
        core_mac = if connected then core_mac else nil,
        core_name = if connected and target_core ~= nil
            then (target_core.name or DEFAULT_CORE_NAME)
            else nil,
        view_mode = effective_mode,
        ai_present = ai_present,
        ai_mac = if ai_present then ai_mac else nil,
        tree_id = if effective_mode == "ai_inspector" then ai_tree.TREE_ID else tree.TREE_ID,
        perspective = if effective_mode == "ai_inspector"
            then ai_tree.RD_INSPECTOR_PERSPECTIVE
            else tree.VIEWER_PERSPECTIVE,
        palette = palette.department_hexes(),
        status = status_label,
        refusal = refusal,
        refusal_label = if refusal ~= nil then ui_label.pack(refusal) else nil,
        labels = CONSOLE_LABELS,
    }
end

local function build_unlock_feed(powered: boolean, target_core: Handle?): UiUnlockFeed?
    if not powered or target_core == nil or not target_core.alive then
        return nil
    end
    return {
        carrier = target_core,
        tree = tree.TREE_ID,
        perspective = tree.VIEWER_PERSPECTIVE,
    }
end

local function sync_console(machine: Handle, prune_only: boolean): ()
    local watch, watch_idx = find_watch(machine)
    if watch == nil or watch_idx == nil then
        return
    end
    if not machine.alive then
        drop_watch(watch_idx)
        return
    end
    local powered = sim.is_powered(machine)
    local own = sim.link_state(machine)
    local network_online = is_online_link(own)
    local target_core: Handle? = nil
    local core_mac: string? = nil
    local ai_body: Handle? = nil
    local ai_mind: Mind? = nil
    local ai_mac: string? = nil
    if powered and network_online then
        target_core, core_mac = core.find_on_network(machine)
        ai_body, ai_mind, ai_mac = ai_tree.find_ai_on_network(machine)
    end
    local ai_present = powered and network_online and ai_body ~= nil and ai_mind ~= nil
    local station_feed = build_unlock_feed(powered, target_core)
    local idx = 1
    while idx <= #watch.readers do
        local entry = watch.readers[idx]
        local viewer = entry.viewer
        if not viewer.alive then
            drop_reader(watch, idx)
        elseif not sim.entity.in_reach(viewer, machine, viewer) or not can_view(viewer) then
            ui.close_all({ owner = machine, viewer = viewer, channel = tuning.CONSOLE_CHANNEL })
            drop_reader(watch, idx)
        else
            local viewer_can_unlock = can_unlock(viewer)
            local downgrade_ai = entry.view_mode == "ai_inspector"
                and (not viewer_can_unlock or not ai_present or ai_mind == nil)
            if downgrade_ai then
                entry.view_mode = "station"
            end
            local lost_station = entry.view_mode == "station" and station_feed == nil
            if prune_only and not downgrade_ai and not lost_station then
                idx += 1
            else
                local viewer_feed: UiUnlockFeed? = if prune_only
                    then nil
                    elseif entry.view_mode == "ai_inspector" and ai_mind ~= nil
                    then ai_tree.feed_for_inspector(ai_mind)
                    else station_feed
                local refused = ui.update({
                    viewer = viewer,
                    owner = machine,
                    channel = tuning.CONSOLE_CHANNEL,
                    view = build_view(
                        machine,
                        viewer,
                        powered,
                        network_online,
                        target_core,
                        core_mac,
                        entry.view_mode,
                        ai_present,
                        ai_mac,
                        entry.refusal
                    ),
                    actions = tuning.CONSOLE_ACTIONS,
                    unlock_feed = viewer_feed,
                })
                if refused ~= nil then
                    drop_reader(watch, idx)
                else
                    idx += 1
                end
            end
        end
    end
    if #watch.readers == 0 then
        drop_watch(watch_idx)
    end
end

local function refresh_console(machine: Handle): ()
    sync_console(machine, false)
end

local function sync_all_consoles(prune_only: boolean): ()
    if #watches == 0 then
        return
    end
    local idx = 1
    while idx <= #watches do
        local machine = watches[idx].machine
        local before = #watches
        sync_console(machine, prune_only)
        if #watches == before then
            idx += 1
        end
    end
end

local function prune_all_console_readers(_changed_core: Handle?): ()
    sync_all_consoles(true)
end

local function refresh_all_consoles(_changed_core: Handle?): ()
    sync_all_consoles(false)
end

function console.reset(): ()
    table.clear(watches)
end

function console.on_initialize(ev: EntityInitializeDonePayload): ()
    if not is_console(ev.entity) then
        return
    end
    sync_appearance(ev.entity)
end

function console.on_despawn(ev: EntityDespawnDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    local idx = 1
    while idx <= #watches do
        if not watches[idx].machine.alive then
            drop_watch(idx)
        else
            idx += 1
        end
    end
end

function console.on_changed(ev: StructureChangedPayload): ()
    if not is_console(ev.structure) then
        return
    end
    sync_appearance(ev.structure)
    refresh_console(ev.structure)
end

function console.on_flow_source(ev: FlowSourceDonePayload): ()
    if not is_console(ev.subject) then
        return
    end
    sync_appearance(ev.subject)
    refresh_console(ev.subject)
end

function console.on_directory_changed(): ()
    refresh_all_consoles(nil)
end

function console.on_transfer_done(ev: EntityTransferDonePayload): ()
    if #watches == 0 or ev.result ~= "done" then
        return
    end
    refresh_all_consoles(nil)
end

function console.on_location_changed(ev: EntityLocationChangedPayload): ()
    if #watches == 0 then
        return
    end
    local entity = ev.entity
    local from_holder = ev.from_holder
    local needs_refresh = ev.from_seat == "card"
    if not needs_refresh then
        for _, watch in watches do
            if watch.machine == entity then
                needs_refresh = true
                break
            end
            for _, entry in watch.readers do
                if entry.viewer == entity or entry.viewer == from_holder then
                    needs_refresh = true
                    break
                end
            end
            if needs_refresh then
                break
            end
        end
    end
    if needs_refresh then
        refresh_all_consoles(nil)
    end
end

function console.on_global_structure_changed(ev: StructureChangedPayload): ()
    if #watches == 0 or is_console(ev.structure) then
        return
    end
    refresh_all_consoles(nil)
end

-- Empty-hand interaction on `research_console`: opens the console UI with the
-- live `unlock_feed` when powered and authorized.
function console.on_use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    if ev.implement ~= nil then
        return { replaced = false }
    end
    local machine = ev.subject
    local actor = ev.actor
    if not is_console(machine) or not actor.alive then
        return true
    end
    if not sim.is_powered(machine) then
        notify(actor, tuning.REFUSAL_KEYS.no_power)
        return true
    end
    if not can_view(actor) then
        notify(actor, tuning.REFUSAL_KEYS.access_denied)
        return true
    end
    local own = sim.link_state(machine)
    local network_online = is_online_link(own)
    local target_core: Handle? = nil
    local core_mac: string? = nil
    local ai_body: Handle? = nil
    local ai_mind: Mind? = nil
    local ai_mac: string? = nil
    if network_online then
        target_core, core_mac = core.find_on_network(machine)
        ai_body, ai_mind, ai_mac = ai_tree.find_ai_on_network(machine)
    end
    local ai_present = network_online and ai_body ~= nil and ai_mind ~= nil
    local watch = ensure_watch(machine)
    local reader = ensure_reader(watch, actor)
    reader.view_mode = "station"
    reader.refusal = nil
    ui.open({
        viewer = actor,
        owner = machine,
        channel = tuning.CONSOLE_CHANNEL,
        presentation_key = tuning.CONSOLE_PRESENTATION,
        view = build_view(
            machine,
            actor,
            true,
            network_online,
            target_core,
            core_mac,
            "station",
            ai_present,
            ai_mac,
            nil
        ),
        actions = tuning.CONSOLE_ACTIONS,
        unlock_feed = build_unlock_feed(true, target_core),
    })
    return true
end

local function fail_act(
    machine: Handle,
    reader: ReaderEntry,
    actor: Handle,
    key: string
): boolean
    reader.refusal = key
    notify(actor, key)
    refresh_console(machine)
    return true
end

local function dispatch_core_op(
    machine: Handle,
    watch: ConsoleWatch,
    reader: ReaderEntry,
    actor: Handle,
    op: core.OpKind,
    target_key: string,
    payload: { [string]: unknown },
    node_id: string?
): boolean
    local own = sim.link_state(machine)
    if not is_online_link(own) or own == nil then
        return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.no_network)
    end
    local target_core, core_mac = core.find_on_network(machine)
    if target_core == nil or core_mac == nil then
        return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.no_core)
    end
    local now = sim.tick()
    local pending_actor = watch.pending_actor
    if
        watch.pending_op ~= nil
        and pending_actor ~= nil
        and pending_actor ~= actor
        and pending_actor.alive
        and now - watch.pending_since <= sim.ticks(tuning.PENDING_SECONDS)
    then
        return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.unreachable)
    end
    reader.refusal = nil
    watch.pending_actor = actor
    watch.pending_op = op
    watch.pending_node = node_id
    watch.pending_core_mac = core_mac
    watch.pending_since = now
    core.authorize_console_op(own.mac, core_mac, op, target_key, actor)
    sim.link.send({
        subject = machine,
        to = core_mac,
        service = tuning.SERVICE,
        payload = payload,
        request = true,
        token = { kind = op },
    })
    return true
end

-- Panel actions on `research_console`: `refresh`, `unlock`, and queue ops.
function console.on_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.channel ~= tuning.CONSOLE_CHANNEL then
        return { replaced = false }
    end
    local machine = ev.subject
    local actor = ev.actor
    if not is_console(machine) or not actor.alive then
        return true
    end
    if not sim.entity.in_reach(actor, machine, actor) then
        return true
    end
    if not sim.is_powered(machine) then
        local watch = find_watch(machine)
        if watch ~= nil then
            local reader = find_reader(watch, actor)
            if reader ~= nil then
                reader.refusal = tuning.REFUSAL_KEYS.no_power
            end
        end
        notify(actor, tuning.REFUSAL_KEYS.no_power)
        refresh_console(machine)
        return true
    end
    if not can_view(actor) then
        notify(actor, tuning.REFUSAL_KEYS.access_denied)
        ui.close_all({ owner = machine, viewer = actor, channel = tuning.CONSOLE_CHANNEL })
        refresh_console(machine)
        return true
    end
    local watch = ensure_watch(machine)
    local reader = ensure_reader(watch, actor)
    if ev.action == "refresh" then
        reader.refusal = nil
        refresh_console(machine)
        local own = sim.link_state(machine)
        if is_online_link(own) then
            local target_core, core_mac = core.find_on_network(machine)
            if target_core ~= nil and core_mac ~= nil then
                sim.link.send({
                    subject = machine,
                    to = core_mac,
                    service = tuning.SERVICE,
                    payload = { op = "status" },
                    request = true,
                    token = { kind = "status" },
                })
            end
        end
        return true
    end
    if ev.action == "view_mode" then
        local requested = ev.value
        if requested ~= "station" and requested ~= "ai_inspector" then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.bad_request)
        end
        if requested == "ai_inspector" then
            if not can_unlock(actor) then
                return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.unauthorized)
            end
            local own = sim.link_state(machine)
            if not is_online_link(own) then
                return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.no_network)
            end
            local ai_body, ai_mind = ai_tree.find_ai_on_network(machine)
            if ai_body == nil or ai_mind == nil then
                return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.unreachable)
            end
            reader.view_mode = "ai_inspector"
        else
            reader.view_mode = "station"
        end
        reader.refusal = nil
        refresh_console(machine)
        return true
    end
    if ev.action == "disk_save" or ev.action == "disk_load" then
        if not can_unlock(actor) then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.unauthorized)
        end
        local disk_op: core.DiskOpKind = ev.action :: core.DiskOpKind
        return dispatch_core_op(
            machine,
            watch,
            reader,
            actor,
            disk_op,
            disk_op,
            { op = disk_op },
            nil
        )
    end
    if ev.action == "unlock" then
        if not can_unlock(actor) then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.unauthorized)
        end
        local node_id = ev.value
        if
            type(node_id) ~= "string"
            or #node_id < 1
            or #node_id > tuning.MAX_NODE_ID_BYTES
            or not tree.has_node(node_id)
        then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.unknown_node)
        end
        return dispatch_core_op(
            machine,
            watch,
            reader,
            actor,
            "unlock",
            node_id,
            { op = "unlock", node = node_id },
            node_id
        )
    end
    if ev.action == "request" then
        local raw_value = ev.value
        if type(raw_value) ~= "string" then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.bad_request)
        end
        local dept, node_id = split_colon(raw_value)
        if
            not queue.is_valid_dept(dept)
            or node_id == nil
            or #node_id < 1
            or #node_id > tuning.MAX_NODE_ID_BYTES
            or not tree.has_node(node_id)
        then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.bad_request)
        end
        if not queue.can_request_dept(actor, dept) then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.dept_denied)
        end
        return dispatch_core_op(
            machine,
            watch,
            reader,
            actor,
            "request",
            dept .. ":" .. node_id,
            { op = "request", dept = dept, node = node_id },
            node_id
        )
    end
    if ev.action == "queue_reorder" then
        if not queue.can_manage(actor) then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.rd_queue_only)
        end
        local raw_value = ev.value
        if type(raw_value) ~= "string" then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.bad_request)
        end
        local id_str, dir = split_colon(raw_value)
        local req_id = parse_positive_int(id_str)
        if req_id == nil or dir == nil or (dir ~= "up" and dir ~= "down") then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.bad_request)
        end
        return dispatch_core_op(
            machine,
            watch,
            reader,
            actor,
            "queue_reorder",
            tostring(req_id) .. ":" .. dir,
            { op = "queue_reorder", request_id = req_id, direction = dir },
            nil
        )
    end
    if ev.action == "queue_approve" then
        if not queue.can_manage(actor) then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.rd_queue_only)
        end
        local raw_value = ev.value
        if type(raw_value) ~= "string" then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.bad_request)
        end
        local req_id = parse_positive_int(raw_value)
        if req_id == nil then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.bad_request)
        end
        return dispatch_core_op(
            machine,
            watch,
            reader,
            actor,
            "queue_approve",
            tostring(req_id),
            { op = "queue_approve", request_id = req_id },
            nil
        )
    end
    if ev.action == "queue_refuse" then
        if not queue.can_manage(actor) then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.rd_queue_only)
        end
        local raw_value = ev.value
        if type(raw_value) ~= "string" then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.bad_request)
        end
        local id_str, raw_reason = split_colon(raw_value)
        local req_id = parse_positive_int(id_str)
        if req_id == nil then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.bad_request)
        end
        if raw_reason ~= nil and #raw_reason > tuning.MAX_REASON_BYTES then
            return fail_act(machine, reader, actor, tuning.REFUSAL_KEYS.bad_request)
        end
        local payload: { [string]: unknown } = {
            op = "queue_refuse",
            request_id = req_id,
        }
        if raw_reason ~= nil and raw_reason ~= "" then
            payload.reason = raw_reason
        end
        return dispatch_core_op(
            machine,
            watch,
            reader,
            actor,
            "queue_refuse",
            tostring(req_id),
            payload,
            nil
        )
    end
    return true
end

-- Settle an addressed `research.core` service reply on `research_console`.
function console.on_reply(ev: LinkServiceReplyPayload): ()
    local machine = ev.self
    if ev.service ~= tuning.SERVICE or not is_console(machine) then
        return
    end
    local watch = find_watch(machine)
    if watch == nil then
        return
    end
    local reply = core.sanitize_reply(ev.payload)
    if reply == nil then
        clear_pending(watch)
        refresh_console(machine)
        return
    end
    if reply.op == "disk_save" or reply.op == "disk_load" then
        local actor = watch.pending_actor
        clear_pending(watch)
        local reader = if actor ~= nil then find_reader(watch, actor) else nil
        if reader ~= nil then
            reader.refusal = if reply.ok then nil else refusal_key_for(reply.reason)
        end
    elseif reply.op ~= "status" and reply.op ~= "query_unlocked" then
        local actor = watch.pending_actor
        clear_pending(watch)
        local reader = if actor ~= nil then find_reader(watch, actor) else nil
        if reply.ok then
            if reader ~= nil then
                reader.refusal = nil
            end
        else
            local key = refusal_key_for(reply.reason)
            if reader ~= nil then
                reader.refusal = key
            end
            notify(actor, key)
        end
    end
    refresh_console(machine)
end

-- Settle a failed addressed send (`link.service.send.done` with result ~= "done").
function console.on_send_done(ev: LinkServiceSendDonePayload): ()
    local machine = ev.self
    if ev.service ~= tuning.SERVICE or ev.result == "done" or not is_console(machine) then
        return
    end
    local own = sim.link_state(machine)
    if own ~= nil then
        core.clear_console_op(own.mac)
    end
    local watch = find_watch(machine)
    if watch == nil then
        return
    end
    local actor = watch.pending_actor
    local was_mutating = watch.pending_op ~= nil
    clear_pending(watch)
    if was_mutating then
        local key = tuning.REFUSAL_KEYS.core_lost
        local reader = if actor ~= nil then find_reader(watch, actor) else nil
        if reader ~= nil then
            reader.refusal = key
        end
        notify(actor, key)
    end
    refresh_console(machine)
end

local function install_global_handlers(): ()
    if global_handlers_installed then
        return
    end
    global_handlers_installed = true
    sim.handle("entity.transfer.done", { kind = "react" }, console.on_transfer_done)
    sim.handle("entity.location.changed", { kind = "react" }, console.on_location_changed)
    sim.handle("structure.changed", { kind = "react" }, console.on_global_structure_changed)
end

-- Bind all `research_console` prototype and global handlers onto `behavior`.
function console.install(behavior: Definition): ()
    tree.define_messages()
    behavior:handle("entity.initialize.done", { kind = "react" }, console.on_initialize)
    behavior:handle("entity.despawn.done", { kind = "react" }, console.on_despawn)
    behavior:handle("structure.changed", { kind = "react" }, console.on_changed)
    behavior:handle("flow.source.done", { kind = "react" }, console.on_flow_source)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, console.on_use)
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, console.on_act)
    behavior:handle("link.service.reply", { kind = "react" }, console.on_reply)
    sim.handle("link.service.send.done", { kind = "react" }, console.on_send_done)
    sim.handle("link.directory.changed", { kind = "react" }, console.on_directory_changed)
    sim.handle("round.bootstrap", { kind = "react" }, console.reset)
    install_global_handlers()
end

-- Prune unauthorized/downgraded readers BEFORE `sim.unlocks.*` buffers effects,
-- and keep open consoles refreshed whenever any core or hosted AI changes state.
core.on_before_mutate(prune_all_console_readers)
ai_tree.on_before_mutate(function()
    prune_all_console_readers(nil)
end)
core.on_change(refresh_all_consoles)
ai_tree.on_change(function()
    refresh_all_consoles(nil)
end)

if sim ~= nil then
    install_global_handlers()
end

-- Lifecycle aliases matching `console.install` naming conventions.
console.on_hand = console.on_use
console.on_service_reply = console.on_reply
console.on_service_send_done = console.on_send_done
console.on_round_bootstrap = console.reset

return table.freeze(console)
