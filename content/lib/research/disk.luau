-- Portable station research backup disks (`.rd`): compact line-oriented
-- serialization of `lunatic/tfs:research.station` unlocks (never points,
-- queues, or AI trees), RD-gated save/load on `research_core`'s floppy drive,
-- unrecognized-line reporting, and the core's drive management script panel.
local core = require("@lib/research/core")
local media_drive = require("@lib/media_drive")
local queue = require("@lib/research/queue")
local tree = require("@lib/research/tree")
local tuning = require("@lib/research/tuning")
local ui_label = require("@lib/ui_label")

local disk = {}

export type DecodedDisk = {
    version: number,
    unlocked: { [string]: number },
    unlocked_count: number,
    unrecognized: { string },
}

type PendingDiskWrite = {
    core: Handle,
    actor: Handle,
    count: number,
}

type CorePanelWatch = {
    machine: Handle,
    viewers: { Handle },
}

disk.EXT = tuning.DISK_EXT
disk.HEADER = tuning.DISK_HEADER
disk.BACKUP_STEM = tuning.DISK_BACKUP_STEM
disk.CHANNEL = tuning.CORE_CHANNEL
disk.MAX_FILE_BYTES = tuning.DISK_MAX_FILE_BYTES

local KEYS = tuning.DISK_KEYS
local DRIVE_SEAT = "drive"
local MAX_RANK = 65535
local MAX_LINE_DISPLAY_BYTES = 64
local WRITE_TOKEN_KIND = "research_disk_save"
local DEFAULT_DISK_NAME = "floppy disk"

local PANEL_LABELS: { [string]: ui_label.PackLabel } = {
    save = ui_label.pack(KEYS.action_save),
    load = ui_label.pack(KEYS.action_load),
    eject = ui_label.pack(KEYS.action_eject),
}
table.freeze(PANEL_LABELS)

local PANEL_TITLE = ui_label.pack(KEYS.panel_title)
local STATUS_POWERED = ui_label.pack(KEYS.status_powered)
local STATUS_UNPOWERED = ui_label.pack(KEYS.status_unpowered)
local DRIVE_EMPTY = ui_label.pack(KEYS.drive_empty)
local RD_REQUIRED = ui_label.pack(KEYS.rd_required)

local EMPTY_ACTIONS: { [string]: number } = {}
table.freeze(EMPTY_ACTIONS)

type MessageSpec = {
    read key: string,
    read placeholders: { string },
}

local DISK_MESSAGES: { MessageSpec } = {
    { key = KEYS.unpowered, placeholders = {} },
    { key = KEYS.rd_only, placeholders = {} },
    { key = KEYS.no_disk, placeholders = {} },
    { key = KEYS.not_writable, placeholders = {} },
    { key = KEYS.too_large, placeholders = {} },
    { key = KEYS.write_failed, placeholders = {} },
    { key = KEYS.saved, placeholders = { "count" } },
    { key = KEYS.saved_empty, placeholders = {} },
    { key = KEYS.no_rd_file, placeholders = {} },
    { key = KEYS.bad_format, placeholders = {} },
    { key = KEYS.unrecognized_line, placeholders = { "line" } },
    { key = KEYS.refused_node, placeholders = { "node" } },
    { key = KEYS.loaded, placeholders = { "count" } },
    { key = KEYS.loaded_none, placeholders = {} },
    { key = KEYS.import_failed, placeholders = {} },
}
table.freeze(DISK_MESSAGES)

-- Deterministic insertion-ordered watches and write receipts (never keyed by Handle).
local watches: { CorePanelWatch } = {}
local pending_writes: { [number]: PendingDiskWrite } = {}
local next_write_id = 0
local defined = false

local function notify(
    actor: Handle?,
    key: string,
    args: { [string]: string | number | boolean | Quantity }?
): ()
    if actor ~= nil and actor.alive then
        sim.message.send({
            recipient = actor,
            message = sim.msg(key, args or {}),
        })
    end
end

local function is_rd(actor: Handle): boolean
    if not actor.alive or queue.is_silicon(actor) then
        return false
    end
    return sim.access.check({ actor = actor, requires = tuning.RD_ACCESS }).allowed
end

disk.is_rd = is_rd

-- Clamp a raw line to valid UTF-8 within `MAX_LINE_DISPLAY_BYTES` with control
-- bytes stripped so corrupted bytes cannot violate message placeholder limits.
local function sanitize_line(raw: string): string
    local clean = string.gsub(raw, "[%z\1-\31\127]", " ")
    local trimmed = string.match(clean, "^%s*(.-)%s*$") or ""
    if #trimmed == 0 then
        return "?"
    end
    if #trimmed <= MAX_LINE_DISPLAY_BYTES then
        return trimmed
    end
    local cut = MAX_LINE_DISPLAY_BYTES
    local after = string.byte(trimmed, cut + 1)
    if after ~= nil and after >= 0x80 and after <= 0xBF then
        while cut > 0 do
            local byte = string.byte(trimmed, cut)
            if byte == nil or byte < 0x80 or byte > 0xBF then
                break
            end
            cut -= 1
        end
        if cut > 0 then
            cut -= 1
        end
    end
    local clipped = string.sub(trimmed, 1, cut)
    return if #clipped > 0 then clipped else "?"
end

local function strip_cr(line: string): string
    local len = #line
    if len > 0 and string.byte(line, len) == 13 then
        return string.sub(line, 1, len - 1)
    end
    return line
end

local function find_watch(machine: Handle): (CorePanelWatch?, number?)
    for idx = 1, #watches do
        if watches[idx].machine == machine then
            return watches[idx], idx
        end
    end
    return nil, nil
end

local function ensure_watch(machine: Handle): CorePanelWatch
    local existing = find_watch(machine)
    if existing ~= nil then
        return existing
    end
    local created: CorePanelWatch = {
        machine = machine,
        viewers = {},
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

local function add_viewer(watch: CorePanelWatch, viewer: Handle): ()
    for _, existing in watch.viewers do
        if existing == viewer then
            return
        end
    end
    watch.viewers[#watch.viewers + 1] = viewer
end

local function drop_viewer(watch: CorePanelWatch, index: number): ()
    for shift = index, #watch.viewers - 1 do
        watch.viewers[shift] = watch.viewers[shift + 1]
    end
    watch.viewers[#watch.viewers] = nil
end

-- Serialize unlocked station nodes into the compact `RD1` line format:
-- line 1 = `RD1`, followed by deterministically sorted `node_id` or
-- `node_id:rank` (when rank > 1). Never serializes points, queues, or AI trees.
function disk.encode(unlocked: { [string]: number }): (string, number)
    local ids: { string } = {}
    for node_id, rank in unlocked do
        if
            type(node_id) == "string"
            and #node_id >= 1
            and #node_id <= tuning.MAX_NODE_ID_BYTES
            and type(rank) == "number"
            and rank >= 1
            and rank <= MAX_RANK
            and rank % 1 == 0
        then
            ids[#ids + 1] = node_id
        end
    end
    table.sort(ids)
    local lines: { string } = { tuning.DISK_HEADER }
    for _, node_id in ids do
        local rank = unlocked[node_id]
        if rank == 1 then
            lines[#lines + 1] = node_id
        else
            lines[#lines + 1] = node_id .. ":" .. tostring(rank)
        end
    end
    return table.concat(lines, "\n") .. "\n", #ids
end

-- Parse an `.rd` file body. Returns nil if the header is missing or not `RD1`.
-- Valid `node_id` / `node_id:rank` entries populate `unlocked`; every other
-- non-empty line is collected in `unrecognized` for player reporting.
function disk.decode(body: string): DecodedDisk?
    if type(body) ~= "string" or #body == 0 or #body > tuning.DISK_MAX_FILE_BYTES then
        return nil
    end
    local total = #body
    local first_nl = string.find(body, "\n", 1, true)
    local header = strip_cr(if first_nl ~= nil then string.sub(body, 1, first_nl - 1) else body)
    if header ~= tuning.DISK_HEADER then
        return nil
    end
    local unlocked: { [string]: number } = {}
    local unlocked_count = 0
    local unrecognized: { string } = {}
    if first_nl == nil then
        return {
            version = tree.VERSION,
            unlocked = unlocked,
            unlocked_count = 0,
            unrecognized = unrecognized,
        }
    end
    local pos = first_nl + 1
    while pos <= total do
        local nl = string.find(body, "\n", pos, true)
        local raw_line = if nl ~= nil then string.sub(body, pos, nl - 1) else string.sub(body, pos)
        local line = strip_cr(raw_line)
        if #line > 0 then
            local bare_id = string.match(line, "^([a-z0-9_]+)$")
            if bare_id ~= nil and #bare_id <= tuning.MAX_NODE_ID_BYTES then
                if unlocked[bare_id] == nil then
                    unlocked_count += 1
                    unlocked[bare_id] = 1
                end
            else
                local ranked_id, rank_str = string.match(line, "^([a-z0-9_]+):([1-9][0-9]*)$")
                local rank = if rank_str ~= nil then tonumber(rank_str) else nil
                if
                    ranked_id ~= nil
                    and #ranked_id <= tuning.MAX_NODE_ID_BYTES
                    and rank ~= nil
                    and rank >= 1
                    and rank <= MAX_RANK
                    and rank % 1 == 0
                then
                    local prev = unlocked[ranked_id]
                    if prev == nil then
                        unlocked_count += 1
                        unlocked[ranked_id] = rank
                    elseif rank > prev then
                        unlocked[ranked_id] = rank
                    end
                else
                    unrecognized[#unrecognized + 1] = sanitize_line(line)
                end
            end
        end
        if nl == nil then
            break
        end
        pos = nl + 1
    end
    return {
        version = tree.VERSION,
        unlocked = unlocked,
        unlocked_count = unlocked_count,
        unrecognized = unrecognized,
    }
end

-- The floppy disk currently seated in `core_entity`'s `drive` slot, if any.
function disk.inserted_floppy(core_entity: Handle): Handle?
    if not core.is_core(core_entity) then
        return nil
    end
    local floppy = sim.seat.contents(core_entity, DRIVE_SEAT)[1]
    if floppy == nil or not floppy.alive then
        return nil
    end
    return floppy
end

-- Locate the backup `.rd` entry on `floppy`: prefers `research_backup.rd`,
-- otherwise the lowest-UID `.rd` entry for deterministic loading of copies.
function disk.find_rd_file(floppy: Handle): DocumentListEntry?
    local entries = sim.documents.list(floppy)
    if entries == nil then
        return nil
    end
    local fallback: DocumentListEntry? = nil
    for _, entry in entries do
        if entry.ext == tuning.DISK_EXT then
            if entry.name == tuning.DISK_BACKUP_STEM then
                return entry
            end
            if fallback == nil or entry.uid < fallback.uid then
                fallback = entry
            end
        end
    end
    return fallback
end

local function build_panel_view(
    core_entity: Handle,
    viewer: Handle
): ({ [string]: unknown }, { [string]: number })
    local powered = sim.is_powered(core_entity)
    local floppy = disk.inserted_floppy(core_entity)
    local drive_label: unknown = DRIVE_EMPTY
    local actions = EMPTY_ACTIONS
    if floppy ~= nil then
        local disk_name = floppy.name or DEFAULT_DISK_NAME
        local rd_entry = disk.find_rd_file(floppy)
        if rd_entry ~= nil then
            drive_label = {
                keyed = {
                    reference = { pack = KEYS.drive_backup },
                    args = {
                        { name = "disk", value = { plain = disk_name } },
                        { name = "file", value = { plain = rd_entry.name .. "." .. rd_entry.ext } },
                    },
                },
            }
        else
            drive_label = {
                keyed = {
                    reference = { pack = KEYS.drive_loaded },
                    args = {
                        { name = "disk", value = { plain = disk_name } },
                    },
                },
            }
        end
        actions = tuning.CORE_ACTIONS
    end
    local view: { [string]: unknown } = {
        title = PANEL_TITLE,
        row_1 = if powered then STATUS_POWERED else STATUS_UNPOWERED,
        row_2 = drive_label,
        labels = PANEL_LABELS,
    }
    if not is_rd(viewer) then
        view.row_3 = RD_REQUIRED
    end
    return view, actions
end

-- Refresh every open `research_core` drive panel on `core_entity`.
function disk.refresh_core(core_entity: Handle): ()
    local watch, watch_idx = find_watch(core_entity)
    if watch == nil or watch_idx == nil then
        return
    end
    if not core.is_core(core_entity) then
        drop_watch(watch_idx)
        return
    end
    local idx = 1
    while idx <= #watch.viewers do
        local viewer = watch.viewers[idx]
        if not viewer.alive or not sim.entity.in_reach(viewer, core_entity, viewer) then
            drop_viewer(watch, idx)
        else
            local view, actions = build_panel_view(core_entity, viewer)
            local refused = ui.update({
                viewer = viewer,
                owner = core_entity,
                channel = tuning.CORE_CHANNEL,
                view = view,
                actions = actions,
            })
            if refused ~= nil then
                drop_viewer(watch, idx)
            else
                idx += 1
            end
        end
    end
    if #watch.viewers == 0 then
        drop_watch(watch_idx)
    end
end

-- Open the `research_core` floppy drive panel for `viewer`.
function disk.open_panel(core_entity: Handle, viewer: Handle): ()
    if not core.is_core(core_entity) or not viewer.alive then
        return
    end
    local watch = ensure_watch(core_entity)
    add_viewer(watch, viewer)
    local view, actions = build_panel_view(core_entity, viewer)
    ui.open({
        viewer = viewer,
        owner = core_entity,
        channel = tuning.CORE_CHANNEL,
        view = view,
        actions = actions,
    })
end

-- Write the core's station unlocks (`lunatic/tfs:research.station`, never
-- balances/queues/AI trees) onto the inserted floppy as `research_backup.rd`.
function disk.save(core_entity: Handle, actor: Handle): (boolean, string?)
    if not core.is_core(core_entity) then
        notify(actor, tuning.REFUSAL_KEYS.no_core)
        return false, "no_core"
    end
    if not sim.is_powered(core_entity) then
        notify(actor, KEYS.unpowered)
        return false, "unpowered"
    end
    if not is_rd(actor) then
        notify(actor, KEYS.rd_only)
        return false, "unauthorized"
    end
    local floppy = disk.inserted_floppy(core_entity)
    if floppy == nil then
        notify(actor, KEYS.no_disk)
        return false, "no_disk"
    end
    local entries = sim.documents.list(floppy)
    if entries == nil then
        notify(actor, KEYS.not_writable)
        return false, "no_store"
    end
    for _, entry in entries do
        if entry.name == tuning.DISK_BACKUP_STEM and entry.ext == tuning.DISK_EXT then
            local existing = sim.documents.read(floppy, if entry.uid == 0 then 0 else entry.uid)
            if existing ~= nil and (existing.fixed or existing.append_only) then
                notify(actor, KEYS.not_writable)
                return false, "not_writable"
            end
            break
        end
    end
    local snapshot = sim.unlocks.export(core_entity, tree.TREE_ID, { include_balances = false })
    if snapshot == nil then
        notify(actor, tuning.REFUSAL_KEYS.not_attached)
        return false, "not_attached"
    end
    local body, count = disk.encode(snapshot.unlocked)
    if #body > tuning.DISK_MAX_FILE_BYTES then
        notify(actor, KEYS.too_large)
        return false, "too_large"
    end
    next_write_id += 1
    local write_id = next_write_id
    pending_writes[write_id] = {
        core = core_entity,
        actor = actor,
        count = count,
    }
    local refusal = sim.documents.write({
        store = floppy,
        name = tuning.DISK_BACKUP_STEM,
        ext = tuning.DISK_EXT,
        body = body,
        overwrite = true,
        actor = actor,
        token = { kind = WRITE_TOKEN_KIND, id = write_id },
    })
    if refusal ~= nil then
        pending_writes[write_id] = nil
        notify(actor, KEYS.write_failed)
        return false, refusal
    end
    return true, nil
end

-- Parse the inserted floppy's `.rd` file, import valid `research.station`
-- unlocks without touching balances or AI trees, and report every unrecognized
-- line or refused node back to `actor`.
function disk.load(core_entity: Handle, actor: Handle): (boolean, string?)
    if not core.is_core(core_entity) then
        notify(actor, tuning.REFUSAL_KEYS.no_core)
        return false, "no_core"
    end
    if not sim.is_powered(core_entity) then
        notify(actor, KEYS.unpowered)
        return false, "unpowered"
    end
    if not is_rd(actor) then
        notify(actor, KEYS.rd_only)
        return false, "unauthorized"
    end
    if sim.unlocks.read(core_entity, tree.TREE_ID) == nil then
        notify(actor, tuning.REFUSAL_KEYS.not_attached)
        return false, "not_attached"
    end
    local floppy = disk.inserted_floppy(core_entity)
    if floppy == nil then
        notify(actor, KEYS.no_disk)
        return false, "no_disk"
    end
    local entry = disk.find_rd_file(floppy)
    if entry == nil then
        notify(actor, KEYS.no_rd_file)
        return false, "no_rd_file"
    end
    local doc = sim.documents.read(floppy, if entry.uid == 0 then 0 else entry.uid)
    if doc == nil or doc.ext ~= tuning.DISK_EXT then
        notify(actor, KEYS.no_rd_file)
        return false, "no_rd_file"
    end
    local parsed = disk.decode(doc.body)
    if parsed == nil then
        notify(actor, KEYS.bad_format)
        return false, "bad_format"
    end
    local applied_count = 0
    local unknown_nodes: { string } = {}
    local refused_nodes: { UnlockRefusedImportNode } = {}
    if parsed.unlocked_count > 0 then
        core.notify_before_mutate(core_entity)
        local report = sim.unlocks.import(core_entity, {
            tree = tree.TREE_ID,
            version = tree.VERSION,
            unlocked = parsed.unlocked,
        }, { mode = "add" })
        if not report.ok then
            notify(actor, KEYS.import_failed)
            return false, report.refusal or "import_failed"
        end
        applied_count = #report.applied_nodes
        for _, node_id in report.unknown_nodes do
            unknown_nodes[#unknown_nodes + 1] = node_id
        end
        table.sort(unknown_nodes)
        for _, refused in report.refused_nodes do
            refused_nodes[#refused_nodes + 1] = refused
        end
    end
    local reported: { [string]: boolean } = {}
    local reported_lines = 0
    for _, bad_line in parsed.unrecognized do
        if reported_lines >= tuning.DISK_MAX_REPORTED_LINES then
            break
        end
        if not reported[bad_line] then
            reported[bad_line] = true
            reported_lines += 1
            notify(actor, KEYS.unrecognized_line, { line = bad_line })
        end
    end
    for _, unknown_id in unknown_nodes do
        if reported_lines >= tuning.DISK_MAX_REPORTED_LINES then
            break
        end
        local clean = sanitize_line(unknown_id)
        if not reported[clean] then
            reported[clean] = true
            reported_lines += 1
            notify(actor, KEYS.unrecognized_line, { line = clean })
        end
    end
    local refused_reported = 0
    for _, refused in refused_nodes do
        if refused_reported >= tuning.DISK_MAX_REPORTED_LINES then
            break
        end
        refused_reported += 1
        notify(actor, KEYS.refused_node, { node = sanitize_line(refused.node) })
    end
    if applied_count > 0 then
        queue.reconcile_core(core_entity)
        notify(actor, KEYS.loaded, { count = applied_count })
        core.notify_changed(core_entity)
    else
        notify(actor, KEYS.loaded_none)
    end
    disk.refresh_core(core_entity)
    return true, nil
end

-- Eject the floppy seated in `core_entity` into `actor`'s free hand or deck.
function disk.eject(core_entity: Handle, actor: Handle): boolean
    if not core.is_core(core_entity) then
        return false
    end
    if disk.inserted_floppy(core_entity) == nil then
        notify(actor, KEYS.no_disk)
        return false
    end
    return media_drive.eject(core_entity, DRIVE_SEAT, actor, core_entity.tile)
end

-- Primary click handler on `research_core`: inserts held floppy or opens the
-- core's drive panel on empty hand; declines other tools for disassembly.
function disk.on_use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    if media_drive.insert(ev) then
        return true
    end
    if ev.implement == nil then
        disk.open_panel(ev.subject, ev.actor)
        return true
    end
    return { replaced = false }
end

-- Panel button handler for `channel = "research_core"`: `save`, `load`, `eject`.
function disk.on_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.channel ~= tuning.CORE_CHANNEL then
        return { replaced = false }
    end
    local machine = ev.subject
    local actor = ev.actor
    if not core.is_core(machine) or not actor.alive then
        return true
    end
    if not sim.entity.in_reach(actor, machine, actor) then
        return true
    end
    if ev.action == "save" then
        disk.save(machine, actor)
    elseif ev.action == "load" then
        disk.load(machine, actor)
    elseif ev.action == "eject" then
        disk.eject(machine, actor)
    end
    return true
end

-- Settle a queued `.rd` backup write once `documents.write.done` commits.
function disk.on_write_done(ev: DocumentsWriteDonePayload): ()
    if type(ev.token) ~= "table" then
        return
    end
    local token = ev.token :: { [string]: unknown }
    if token.kind ~= WRITE_TOKEN_KIND or type(token.id) ~= "number" then
        return
    end
    local write_id = token.id :: number
    local pending = pending_writes[write_id]
    if pending == nil then
        return
    end
    pending_writes[write_id] = nil
    if ev.result ~= "done" then
        notify(pending.actor, KEYS.write_failed)
        return
    end
    if pending.count > 0 then
        notify(pending.actor, KEYS.saved, { count = pending.count })
    else
        notify(pending.actor, KEYS.saved_empty)
    end
    if pending.core.alive then
        disk.refresh_core(pending.core)
    end
end

-- Refresh open core panels and linked consoles after floppy insert or eject.
function disk.on_transfer_done(ev: EntityTransferDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    if ev.seat == DRIVE_SEAT and core.is_core(ev.holder) and ev.holder ~= nil then
        disk.refresh_core(ev.holder)
        core.notify_changed(ev.holder)
    end
    if ev.from_seat == DRIVE_SEAT and core.is_core(ev.from_holder) and ev.from_holder ~= nil then
        disk.refresh_core(ev.from_holder)
        core.notify_changed(ev.from_holder)
    end
end

function disk.on_location_changed(ev: EntityLocationChangedPayload): ()
    if ev.from_seat == DRIVE_SEAT and core.is_core(ev.from_holder) and ev.from_holder ~= nil then
        disk.refresh_core(ev.from_holder)
        core.notify_changed(ev.from_holder)
    end
end

-- Refresh open core panels whenever a core changes power, structure, or despawns.
function disk.on_core_change(entity: Handle?): ()
    if entity ~= nil then
        disk.refresh_core(entity)
        return
    end
    local idx = 1
    while idx <= #watches do
        local machine = watches[idx].machine
        local before = #watches
        disk.refresh_core(machine)
        if #watches == before then
            idx += 1
        end
    end
end

function disk.reset(): ()
    table.clear(watches)
    table.clear(pending_writes)
    next_write_id = 0
end

local function handle_remote_disk_op(
    core_entity: Handle,
    actor: Handle,
    op: core.DiskOpKind
): (boolean, string?)
    if op == "disk_save" then
        return disk.save(core_entity, actor)
    end
    return disk.load(core_entity, actor)
end

-- Define all `research.disk.*` message keys once at round load and wire core callbacks.
function disk.define(): ()
    if defined then
        return
    end
    defined = true
    for _, spec in DISK_MESSAGES do
        sim.define("message", spec.key, { placeholders = spec.placeholders })
    end
    core.set_disk_handler(handle_remote_disk_op)
    core.on_change(disk.on_core_change)
end

return table.freeze(disk)
