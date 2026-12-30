-- Research protolathe: queries the linked `research_core` on its own device
-- network via addressed `research.core` `op = "query_unlocked"`, maintains a
-- bounded free print queue over `lib/research/designs.luau`, draws active
-- power and shows `protolathe_n` while printing, stops cleanly on power loss,
-- and spawns finished components onto its own tile from the player-triggered
-- `interaction.act` task so in-flight prints complete even if the player walks
-- away or the network is cut.
local terminal = require("@lib/vault/terminal")
local panel = require("@lib/vault/panel")
local core = require("@lib/research/core")
local designs = require("@lib/research/designs")
local printing = require("@lib/printing")
local tuning = require("@lib/research/tuning")
local ui_label = require("@lib/ui_label")

local protolathe = {}

export type LatheDesignView = {
    read id: string,
    read item: string,
    read category: designs.DesignCategory,
    read sprite: string,
    read label_key: string,
    read tier: number,
    read print_seconds: number,
    read requires_word: string?,
}

export type LatheQueueItemView = {
    read id: number,
    read design_id: string,
    read item: string,
    read sprite: string,
    read label_key: string,
    read active: boolean,
    read print_seconds: number,
}

export type LatheView = {
    read kind: string,
    read title: ui_label.PackLabel,
    read powered: boolean,
    read panel_open: boolean,
    read network_online: boolean,
    read connected: boolean,
    read synced: boolean,
    read core_mac: string?,
    read core_name: string?,
    read status: ui_label.PackLabel,
    read printing: boolean,
    read queue_cap: number,
    read queue: { LatheQueueItemView },
    read categories: { designs.DesignCategory },
    read designs: { LatheDesignView },
    read notice: string?,
    read notice_label: ui_label.PackLabel?,
    read refusal: string?,
    read refusal_label: ui_label.PackLabel?,
}

type QueueEntry = {
    id: number,
    design_id: string,
    canceled: boolean,
}

type ReaderEntry = {
    viewer: Handle,
    refusal: string?,
}

type LatheRecord = {
    machine: Handle,
    readers: { ReaderEntry },
    queue: { QueueEntry },
    active: QueueEntry?,
    active_started_tick: number,
    active_deadline_tick: number,
    running: boolean,
    run_id: number,
    task: Task?,
    next_job_id: number,
    synced_core_mac: string?,
    synced_words: { [string]: boolean },
    notice: string?,
}

protolathe.PROTOTYPE = "protolathe"
protolathe.CHANNEL = "protolathe"
protolathe.PRESENTATION = "research/protolathe"
protolathe.VIEW_KIND = "protolathe"
protolathe.MAX_QUEUE = 8
protolathe.IDLE_DRAW_W = 50
protolathe.ACTIVE_DRAW_W = 1000
protolathe.BUSY_FIELD = "lunatic/tfs:protolathe_busy"

local SLICE_SECONDS = 0.25
local MAX_RUNNER_JOBS = 64
local LAYER_ACTIVE = "protolathe_n"
local LAYER_OPEN = "protolathe_t"
local SOUND_FINISHED = "vend"

local ACTIONS: { [string]: number } = {
    materials = 4,
    print = 64,
    cancel = 16,
    sync = 4,
}
table.freeze(ACTIONS)
protolathe.ACTIONS = ACTIONS

local REFUSAL_KEYS: { [string]: string } = {
    core_lost = "lunatic/tfs:research.lathe.refusal.core_lost",
    design_locked = "lunatic/tfs:research.lathe.refusal.design_locked",
    no_core = "lunatic/tfs:research.lathe.refusal.no_core",
    no_network = "lunatic/tfs:research.lathe.refusal.no_network",
    no_power = "lunatic/tfs:research.lathe.refusal.no_power",
    panel_open = "lunatic/tfs:research.lathe.refusal.panel_open",
    power_lost = "lunatic/tfs:research.lathe.refusal.power_lost",
    queue_full = "lunatic/tfs:research.lathe.refusal.queue_full",
    spawn_failed = "lunatic/tfs:research.lathe.refusal.spawn_failed",
    unknown_design = "lunatic/tfs:research.lathe.refusal.unknown_design",
}
table.freeze(REFUSAL_KEYS)
protolathe.REFUSAL_KEYS = REFUSAL_KEYS

local MESSAGE_KEYS: { string } = {
    REFUSAL_KEYS.core_lost,
    REFUSAL_KEYS.design_locked,
    REFUSAL_KEYS.no_core,
    REFUSAL_KEYS.no_network,
    REFUSAL_KEYS.no_power,
    REFUSAL_KEYS.panel_open,
    REFUSAL_KEYS.power_lost,
    REFUSAL_KEYS.queue_full,
    REFUSAL_KEYS.spawn_failed,
    REFUSAL_KEYS.unknown_design,
}
table.freeze(MESSAGE_KEYS)

local TITLE_LABEL = ui_label.pack("lunatic/tfs:research.lathe.title")
local STATUS_ONLINE_LABEL = ui_label.pack("lunatic/tfs:research.lathe.status_online")
local STATUS_STANDALONE_LABEL = ui_label.pack("lunatic/tfs:research.lathe.status_standalone")
local STATUS_PRINTING_LABEL = ui_label.pack("lunatic/tfs:research.lathe.status_printing")
local STATUS_UNPOWERED_LABEL = ui_label.pack("lunatic/tfs:research.lathe.status_unpowered")
local STATUS_PANEL_OPEN_LABEL = ui_label.pack("lunatic/tfs:research.lathe.status_panel_open")

-- Deterministic insertion-ordered lathe roster (never keyed by Handle).
local lathes: { LatheRecord } = {}
local defined = false

local function is_lathe(entity: Handle?): boolean
    return entity ~= nil
        and entity.alive
        and (entity.base or entity.prototype) == protolathe.PROTOTYPE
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

local function notify(actor: Handle?, key: string): ()
    if actor ~= nil and actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    end
end

local function set_draw_w(machine: Handle, watts: number): ()
    if not machine.alive then
        return
    end
    sim.property.set({
        subject = machine,
        values = { draw_w = watts },
    })
end

local function sync_appearance(machine: Handle, active_printing: boolean): ()
    if not machine.alive then
        return
    end
    local layers: { string } = {}
    local open = machine.state == "panel_open"
    if open then
        layers[#layers + 1] = LAYER_OPEN
    end
    if active_printing and not open and sim.is_powered(machine) then
        layers[#layers + 1] = LAYER_ACTIVE
    end
    sim.appearance.set_layers({
        subject = machine,
        layers = layers,
    })
end

local function find_record(machine: Handle): (LatheRecord?, number?)
    for idx = 1, #lathes do
        if lathes[idx].machine == machine then
            return lathes[idx], idx
        end
    end
    return nil, nil
end

local function ensure_record(machine: Handle): LatheRecord
    local existing = find_record(machine)
    if existing ~= nil then
        return existing
    end
    local created: LatheRecord = {
        machine = machine,
        readers = {},
        queue = {},
        active = nil,
        active_started_tick = 0,
        active_deadline_tick = 0,
        running = false,
        run_id = 0,
        task = nil,
        next_job_id = 0,
        synced_core_mac = nil,
        synced_words = {},
        notice = nil,
    }
    lathes[#lathes + 1] = created
    return created
end

local function drop_record(index: number): ()
    for shift = index, #lathes - 1 do
        lathes[shift] = lathes[shift + 1]
    end
    lathes[#lathes] = nil
end

local function prune_dead_lathes(): ()
    local idx = 1
    while idx <= #lathes do
        if not lathes[idx].machine.alive then
            drop_record(idx)
        else
            idx += 1
        end
    end
end

local function find_reader(rec: LatheRecord, viewer: Handle): (ReaderEntry?, number?)
    for idx = 1, #rec.readers do
        if rec.readers[idx].viewer == viewer then
            return rec.readers[idx], idx
        end
    end
    return nil, nil
end

local function ensure_reader(rec: LatheRecord, viewer: Handle): ReaderEntry
    local existing = find_reader(rec, viewer)
    if existing ~= nil then
        return existing
    end
    local created: ReaderEntry = {
        viewer = viewer,
        refusal = nil,
    }
    rec.readers[#rec.readers + 1] = created
    return created
end

local function drop_reader(rec: LatheRecord, index: number): ()
    for shift = index, #rec.readers - 1 do
        rec.readers[shift] = rec.readers[shift + 1]
    end
    rec.readers[#rec.readers] = nil
end

local function pending_count(rec: LatheRecord): number
    return (if rec.active ~= nil then 1 else 0) + #rec.queue
end

local function current_words(
    rec: LatheRecord,
    connected: boolean,
    core_mac: string?
): { [string]: boolean }?
    if not connected or core_mac == nil or rec.synced_core_mac ~= core_mac then
        return nil
    end
    return rec.synced_words
end

-- Drops waiting queued entries whose unlock grant is no longer held.
-- An in-flight `rec.active` job is never touched here so it finishes cleanly.
local function prune_locked_queue(rec: LatheRecord, words: { [string]: boolean }?): boolean
    local removed = false
    local write_idx = 1
    for read_idx = 1, #rec.queue do
        local entry = rec.queue[read_idx]
        local spec = designs.get(entry.design_id)
        if spec ~= nil and not entry.canceled and designs.is_available(spec, words) then
            if write_idx ~= read_idx then
                rec.queue[write_idx] = entry
            end
            write_idx += 1
        else
            removed = true
        end
    end
    for idx = write_idx, #rec.queue do
        rec.queue[idx] = nil
    end
    if removed then
        rec.notice = REFUSAL_KEYS.core_lost
    end
    return removed
end

local function clear_sync(rec: LatheRecord, prune_waiting: boolean): ()
    rec.synced_core_mac = nil
    table.clear(rec.synced_words)
    if prune_waiting then
        prune_locked_queue(rec, nil)
    end
end

local function send_query_unlocked(machine: Handle, core_mac: string): ()
    sim.link.send({
        subject = machine,
        to = core_mac,
        service = tuning.SERVICE,
        payload = { op = "query_unlocked" },
        request = true,
        token = { kind = "query_unlocked", core_mac = core_mac },
    })
end

local function reconcile_core(
    rec: LatheRecord,
    send_if_connected: boolean
): (boolean, boolean, Handle?, string?)
    local machine = rec.machine
    local powered = sim.is_powered(machine)
    local own = sim.link_state(machine)
    local network_online = is_online_link(own)
    local target_core: Handle? = nil
    local core_mac: string? = nil
    if powered and network_online then
        target_core, core_mac = core.find_on_network(machine)
    end
    local connected = powered and network_online and target_core ~= nil and core_mac ~= nil
    if not connected then
        if rec.synced_core_mac ~= nil then
            clear_sync(rec, true)
        else
            prune_locked_queue(rec, nil)
        end
        return powered, network_online, nil, nil
    end
    if core_mac ~= nil and rec.synced_core_mac ~= nil and rec.synced_core_mac ~= core_mac then
        clear_sync(rec, true)
    end
    if send_if_connected and core_mac ~= nil then
        send_query_unlocked(machine, core_mac)
    end
    return powered, network_online, target_core, core_mac
end

local function build_view(
    rec: LatheRecord,
    powered: boolean,
    network_online: boolean,
    target_core: Handle?,
    core_mac: string?,
    refusal: string?
): LatheView
    local machine = rec.machine
    local panel_open = machine.state == "panel_open"
    local connected = powered and network_online and target_core ~= nil and core_mac ~= nil
    local synced = connected and core_mac ~= nil and rec.synced_core_mac == core_mac
    local words = current_words(rec, connected, core_mac)
    local is_printing = rec.active ~= nil

    local status_label = if not powered
        then STATUS_UNPOWERED_LABEL
        elseif panel_open then STATUS_PANEL_OPEN_LABEL
        elseif is_printing then STATUS_PRINTING_LABEL
        elseif connected then STATUS_ONLINE_LABEL
        else STATUS_STANDALONE_LABEL

    local queue_rows: { LatheQueueItemView } = {}
    if rec.active ~= nil then
        local active_spec = designs.get(rec.active.design_id)
        if active_spec ~= nil then
            queue_rows[#queue_rows + 1] = {
                id = rec.active.id,
                design_id = active_spec.id,
                item = active_spec.item,
                sprite = active_spec.sprite,
                label_key = active_spec.label_key,
                active = true,
                print_seconds = active_spec.print_seconds,
            }
        end
    end
    for _, queued in rec.queue do
        local qspec = designs.get(queued.design_id)
        if qspec ~= nil and not queued.canceled then
            queue_rows[#queue_rows + 1] = {
                id = queued.id,
                design_id = qspec.id,
                item = qspec.item,
                sprite = qspec.sprite,
                label_key = qspec.label_key,
                active = false,
                print_seconds = qspec.print_seconds,
            }
        end
    end

    local available_specs = designs.available(words)
    local design_rows: { LatheDesignView } = {}
    local seen_categories: { [string]: boolean } = {}
    for _, spec in available_specs do
        seen_categories[spec.category] = true
        design_rows[#design_rows + 1] = {
            id = spec.id,
            item = spec.item,
            category = spec.category,
            sprite = spec.sprite,
            label_key = spec.label_key,
            tier = spec.tier,
            print_seconds = spec.print_seconds,
            requires_word = spec.requires_word,
        }
    end
    local categories: { designs.DesignCategory } = {}
    for _, category in designs.CATEGORY_ORDER do
        if seen_categories[category] then
            categories[#categories + 1] = category
        end
    end

    return {
        kind = protolathe.VIEW_KIND,
        title = TITLE_LABEL,
        powered = powered,
        panel_open = panel_open,
        network_online = network_online,
        connected = connected,
        synced = synced,
        core_mac = if connected then core_mac else nil,
        core_name = if connected and target_core ~= nil then target_core.name else nil,
        status = status_label,
        printing = is_printing,
        queue_cap = protolathe.MAX_QUEUE,
        queue = queue_rows,
        categories = categories,
        designs = design_rows,
        notice = rec.notice,
        notice_label = if rec.notice ~= nil then ui_label.pack(rec.notice) else nil,
        refusal = refusal,
        refusal_label = if refusal ~= nil then ui_label.pack(refusal) else nil,
    }
end

local function refresh_lathe(machine: Handle): ()
    local rec = find_record(machine)
    if rec == nil or not machine.alive then
        return
    end
    if #rec.readers == 0 then
        return
    end
    local powered, network_online, target_core, core_mac = reconcile_core(rec, false)
    local idx = 1
    while idx <= #rec.readers do
        local entry = rec.readers[idx]
        local viewer = entry.viewer
        if not viewer.alive or not sim.entity.in_reach(viewer, machine, viewer) then
            drop_reader(rec, idx)
        else
            local refused = ui.update({
                viewer = viewer,
                owner = machine,
                channel = protolathe.CHANNEL,
                view = build_view(
                    rec,
                    powered,
                    network_online,
                    target_core,
                    core_mac,
                    entry.refusal
                ),
                actions = ACTIONS,
            })
            if refused ~= nil then
                drop_reader(rec, idx)
            else
                idx += 1
            end
        end
    end
end

local function finish_idle(rec: LatheRecord): ()
    local machine = rec.machine
    rec.running = false
    rec.task = nil
    rec.active = nil
    rec.active_started_tick = 0
    rec.active_deadline_tick = 0
    if machine.alive then
        sim.field.clear({ entity = machine, key = protolathe.BUSY_FIELD })
        set_draw_w(machine, protolathe.IDLE_DRAW_W)
        sync_appearance(machine, false)
        refresh_lathe(machine)
    end
end

local function abort_printing(rec: LatheRecord, reason_key: string?): ()
    local machine = rec.machine
    local had_work = rec.running or rec.active ~= nil or #rec.queue > 0
    rec.run_id += 1
    local running_task = rec.task
    rec.task = nil
    rec.running = false
    rec.active = nil
    rec.active_started_tick = 0
    rec.active_deadline_tick = 0
    table.clear(rec.queue)
    if had_work and reason_key ~= nil then
        rec.notice = reason_key
    elseif reason_key == nil then
        rec.notice = nil
    end
    if machine.alive then
        sim.field.clear({ entity = machine, key = protolathe.BUSY_FIELD })
        set_draw_w(machine, protolathe.IDLE_DRAW_W)
        sync_appearance(machine, false)
    end
    if running_task ~= nil then
        running_task:cancel()
    end
    if machine.alive then
        refresh_lathe(machine)
    end
end

local function pop_next_eligible(rec: LatheRecord): QueueEntry?
    local powered, network_online, target_core, core_mac = reconcile_core(rec, false)
    local connected = powered and network_online and target_core ~= nil and core_mac ~= nil
    local words = current_words(rec, connected, core_mac)
    local pruned_locked = false
    while #rec.queue > 0 do
        local head = rec.queue[1]
        for shift = 1, #rec.queue - 1 do
            rec.queue[shift] = rec.queue[shift + 1]
        end
        rec.queue[#rec.queue] = nil
        local spec = designs.get(head.design_id)
        if spec ~= nil and not head.canceled then
            if designs.is_available(spec, words) then
                if pruned_locked then
                    rec.notice = REFUSAL_KEYS.core_lost
                end
                return head
            end
            pruned_locked = true
        end
    end
    if pruned_locked then
        rec.notice = REFUSAL_KEYS.core_lost
    end
    return nil
end

local function begin_job(rec: LatheRecord, job: QueueEntry, spec: designs.DesignSpec): ()
    local machine = rec.machine
    local now = sim.tick()
    local deadline = now + sim.ticks(spec.print_seconds)
    rec.active = job
    rec.active_started_tick = now
    rec.active_deadline_tick = deadline
    sim.field.set({
        entity = machine,
        key = protolathe.BUSY_FIELD,
        value = sim.seconds(deadline),
    })
    set_draw_w(machine, protolathe.ACTIVE_DRAW_W)
    sync_appearance(machine, true)
end

-- Executes inside a `sim.spawn_task(machine, ...)` created directly from a
-- player-triggered `interaction.act` so `sim.entity.spawn` retains its live
-- actor and lathe tile anchor even if the player walks away.
local function run_queue(rec: LatheRecord, my_run_id: number): ()
    local machine = rec.machine
    for _ = 1, MAX_RUNNER_JOBS do
        if rec.run_id ~= my_run_id or not machine.alive then
            return
        end
        if rec.active == nil then
            local next_job = pop_next_eligible(rec)
            if next_job == nil then
                break
            end
            local next_spec = designs.get(next_job.design_id)
            if next_spec == nil then
                continue
            end
            if not sim.is_powered(machine) then
                abort_printing(rec, REFUSAL_KEYS.power_lost)
                return
            end
            if machine.state == "panel_open" then
                abort_printing(rec, REFUSAL_KEYS.panel_open)
                return
            end
            begin_job(rec, next_job, next_spec)
            refresh_lathe(machine)
        end

        local active_job = rec.active
        if active_job == nil then
            break
        end
        local spec = designs.get(active_job.design_id)
        if spec == nil then
            rec.active = nil
            continue
        end

        local slice_ticks = math.max(1, sim.ticks(SLICE_SECONDS))
        local max_slices = math.max(1, (sim.ticks(spec.print_seconds) // slice_ticks) + 8)
        local aborted = false
        for _ = 1, max_slices do
            if rec.run_id ~= my_run_id or not machine.alive then
                return
            end
            if active_job.canceled then
                aborted = true
                break
            end
            if not sim.is_powered(machine) then
                abort_printing(rec, REFUSAL_KEYS.power_lost)
                return
            end
            if machine.state == "panel_open" then
                abort_printing(rec, REFUSAL_KEYS.panel_open)
                return
            end
            local remaining = rec.active_deadline_tick - sim.tick()
            if remaining <= 0 then
                break
            end
            local wait_ticks = if remaining < slice_ticks then remaining else slice_ticks
            sim.sleep(sim.seconds(wait_ticks))
        end

        if rec.run_id ~= my_run_id or not machine.alive then
            return
        end
        if active_job.canceled or aborted then
            rec.active = nil
            rec.active_started_tick = 0
            rec.active_deadline_tick = 0
            refresh_lathe(machine)
            continue
        end
        if not sim.is_powered(machine) then
            abort_printing(rec, REFUSAL_KEYS.power_lost)
            return
        end
        if machine.state == "panel_open" then
            abort_printing(rec, REFUSAL_KEYS.panel_open)
            return
        end

        local tile = machine.tile
        if tile ~= nil then
            local refusal = sim.entity.spawn({
                definition = spec.item,
                at = tile,
            })
            if refusal ~= nil then
                rec.notice = REFUSAL_KEYS.spawn_failed
            else
                sim.sound.play({ sound = SOUND_FINISHED, at = tile })
            end
        end

        rec.active = nil
        rec.active_started_tick = 0
        rec.active_deadline_tick = 0
        refresh_lathe(machine)
    end

    if rec.run_id == my_run_id then
        finish_idle(rec)
    end
end

-- Must ONLY be called from a player-triggered `interaction.act` handler.
local function start_runner(rec: LatheRecord): boolean
    local machine = rec.machine
    if not machine.alive or not sim.is_powered(machine) or machine.state == "panel_open" then
        return false
    end
    local next_job = pop_next_eligible(rec)
    if next_job == nil then
        finish_idle(rec)
        return false
    end
    local spec = designs.get(next_job.design_id)
    if spec == nil then
        finish_idle(rec)
        return false
    end
    rec.run_id += 1
    local my_run_id = rec.run_id
    rec.running = true
    begin_job(rec, next_job, spec)
    rec.task = sim.spawn_task(machine, function()
        local ok = pcall(run_queue, rec, my_run_id)
        if not ok and rec.run_id == my_run_id then
            finish_idle(rec)
        end
    end)
    return true
end

local function recover_stale_runner(rec: LatheRecord): ()
    if not rec.running then
        return
    end
    local deadline = sim.field.get(rec.machine, protolathe.BUSY_FIELD)
    if not printing.live(deadline, sim.seconds(sim.tick())) then
        abort_printing(rec, nil)
    end
end

local function parse_job_id(raw: unknown): number?
    if type(raw) ~= "string" or #raw == 0 then
        return nil
    end
    local num = tonumber(raw)
    if num == nil or num ~= num or num < 1 or num % 1 ~= 0 then
        return nil
    end
    return num
end

local function sync_all_lathes(): ()
    prune_dead_lathes()
    for _, rec in lathes do
        if rec.machine.alive then
            reconcile_core(rec, true)
            refresh_lathe(rec.machine)
        end
    end
end

local function on_core_change(_changed_core: Handle?): ()
    sync_all_lathes()
end

function protolathe.reset(): ()
    table.clear(lathes)
end

function protolathe.define(): ()
    if defined then
        return
    end
    defined = true
    sim.define("entity_field", protolathe.BUSY_FIELD, {
        schema = "float",
        replicate = "server",
    })
    for _, key in MESSAGE_KEYS do
        sim.define("message", key, { placeholders = {} })
    end
end

function protolathe.on_initialize(ev: EntityInitializeDonePayload): ()
    local machine = ev.entity
    if not is_lathe(machine) then
        return
    end
    local rec = ensure_record(machine)
    set_draw_w(machine, protolathe.IDLE_DRAW_W)
    sync_appearance(machine, false)
    reconcile_core(rec, true)
end

function protolathe.on_despawn(ev: EntityDespawnDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    prune_dead_lathes()
end

function protolathe.on_changed(ev: StructureChangedPayload): ()
    local machine = ev.structure
    if not is_lathe(machine) then
        return
    end
    local rec = ensure_record(machine)
    if machine.state == "panel_open" and (rec.running or rec.active ~= nil or #rec.queue > 0) then
        abort_printing(rec, REFUSAL_KEYS.panel_open)
        return
    end
    sync_appearance(machine, rec.active ~= nil)
    refresh_lathe(machine)
end

function protolathe.on_flow_source(ev: FlowSourceDonePayload): ()
    local machine = ev.subject
    if not is_lathe(machine) then
        return
    end
    local rec = ensure_record(machine)
    if not sim.is_powered(machine) then
        if rec.running or rec.active ~= nil or #rec.queue > 0 then
            abort_printing(rec, REFUSAL_KEYS.power_lost)
        else
            sync_appearance(machine, false)
            refresh_lathe(machine)
        end
        return
    end
    sync_appearance(machine, rec.active ~= nil)
    reconcile_core(rec, true)
    refresh_lathe(machine)
end

function protolathe.on_directory_changed(): ()
    sync_all_lathes()
end

function protolathe.on_use(ev: InteractionUsePayload): boolean | { [string]: any }
    if ev.implement ~= nil then
        return terminal.use(ev)
    end
    local machine = ev.subject
    local actor = ev.actor
    if not is_lathe(machine) or not actor.alive then
        return true
    end
    local rec = ensure_record(machine)
    recover_stale_runner(rec)
    local reader = ensure_reader(rec, actor)
    reader.refusal = nil
    local powered, network_online, target_core, core_mac = reconcile_core(rec, true)
    ui.open({
        viewer = actor,
        owner = machine,
        channel = protolathe.CHANNEL,
        presentation_key = protolathe.PRESENTATION,
        view = build_view(rec, powered, network_online, target_core, core_mac, nil),
        actions = ACTIONS,
    })
    return true
end

function protolathe.on_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.channel ~= protolathe.CHANNEL then
        return terminal.act(ev)
    end
    local machine = ev.subject
    local actor = ev.actor
    if not is_lathe(machine) or not actor.alive then
        return true
    end
    if not sim.entity.in_reach(actor, machine, actor) then
        return true
    end
    local rec = ensure_record(machine)
    recover_stale_runner(rec)
    local reader = ensure_reader(rec, actor)

    if ev.action == "materials" then
        panel.open(actor, machine)
        return true
    end
    if ev.action == "sync" then
        if not sim.is_powered(machine) then
            reader.refusal = REFUSAL_KEYS.no_power
            notify(actor, REFUSAL_KEYS.no_power)
            refresh_lathe(machine)
            return true
        end
        local own = sim.link_state(machine)
        if not is_online_link(own) then
            clear_sync(rec, true)
            reader.refusal = REFUSAL_KEYS.no_network
            notify(actor, REFUSAL_KEYS.no_network)
            refresh_lathe(machine)
            return true
        end
        local target_core, core_mac = core.find_on_network(machine)
        if target_core == nil or core_mac == nil then
            clear_sync(rec, true)
            reader.refusal = REFUSAL_KEYS.no_core
            notify(actor, REFUSAL_KEYS.no_core)
            refresh_lathe(machine)
            return true
        end
        reader.refusal = nil
        rec.notice = nil
        if rec.synced_core_mac ~= nil and rec.synced_core_mac ~= core_mac then
            clear_sync(rec, true)
        end
        send_query_unlocked(machine, core_mac)
        refresh_lathe(machine)
        return true
    end

    if ev.action == "cancel" then
        reader.refusal = nil
        local raw = ev.value
        if raw == nil or raw == "" or raw == "all" then
            abort_printing(rec, nil)
            return true
        end
        local job_id = parse_job_id(raw)
        if job_id == nil then
            refresh_lathe(machine)
            return true
        end
        if rec.active ~= nil and rec.active.id == job_id then
            rec.run_id += 1
            local running_task = rec.task
            rec.task = nil
            rec.running = false
            rec.active = nil
            rec.active_started_tick = 0
            rec.active_deadline_tick = 0
            if running_task ~= nil then
                running_task:cancel()
            end
            if #rec.queue > 0 and sim.is_powered(machine) and machine.state ~= "panel_open" then
                start_runner(rec)
                refresh_lathe(machine)
            else
                finish_idle(rec)
            end
            return true
        end
        for idx = 1, #rec.queue do
            if rec.queue[idx].id == job_id then
                for shift = idx, #rec.queue - 1 do
                    rec.queue[shift] = rec.queue[shift + 1]
                end
                rec.queue[#rec.queue] = nil
                break
            end
        end
        refresh_lathe(machine)
        return true
    end

    if ev.action ~= "print" then
        return true
    end

    if not sim.is_powered(machine) then
        reader.refusal = REFUSAL_KEYS.no_power
        notify(actor, REFUSAL_KEYS.no_power)
        refresh_lathe(machine)
        return true
    end
    if machine.state == "panel_open" then
        reader.refusal = REFUSAL_KEYS.panel_open
        notify(actor, REFUSAL_KEYS.panel_open)
        refresh_lathe(machine)
        return true
    end

    local design_id = ev.value
    if type(design_id) ~= "string" then
        reader.refusal = REFUSAL_KEYS.unknown_design
        notify(actor, REFUSAL_KEYS.unknown_design)
        refresh_lathe(machine)
        return true
    end
    local spec = designs.get(design_id)
    if spec == nil then
        reader.refusal = REFUSAL_KEYS.unknown_design
        notify(actor, REFUSAL_KEYS.unknown_design)
        refresh_lathe(machine)
        return true
    end

    local powered, network_online, target_core, core_mac = reconcile_core(rec, false)
    local connected = powered and network_online and target_core ~= nil and core_mac ~= nil
    local words = current_words(rec, connected, core_mac)
    if not designs.is_available(spec, words) then
        reader.refusal = REFUSAL_KEYS.design_locked
        notify(actor, REFUSAL_KEYS.design_locked)
        refresh_lathe(machine)
        return true
    end

    if pending_count(rec) >= protolathe.MAX_QUEUE then
        reader.refusal = REFUSAL_KEYS.queue_full
        notify(actor, REFUSAL_KEYS.queue_full)
        refresh_lathe(machine)
        return true
    end

    reader.refusal = nil
    rec.notice = nil
    rec.next_job_id += 1
    rec.queue[#rec.queue + 1] = {
        id = rec.next_job_id,
        design_id = spec.id,
        canceled = false,
    }
    if not rec.running then
        start_runner(rec)
    end
    refresh_lathe(machine)
    return true
end

function protolathe.on_reply(ev: LinkServiceReplyPayload): ()
    local machine = ev.self
    if ev.service ~= tuning.SERVICE or not is_lathe(machine) then
        return
    end
    local rec = find_record(machine)
    if rec == nil then
        return
    end
    local reply = core.sanitize_reply(ev.payload)
    if reply == nil or reply.op ~= "query_unlocked" then
        return
    end
    local target_core, core_mac = core.find_on_network(machine)
    if target_core == nil or core_mac == nil or ev.from ~= core_mac then
        clear_sync(rec, true)
        refresh_lathe(machine)
        return
    end
    if not reply.ok or reply.words == nil then
        clear_sync(rec, true)
        refresh_lathe(machine)
        return
    end
    table.clear(rec.synced_words)
    for _, word in reply.words do
        rec.synced_words[word] = true
    end
    rec.synced_core_mac = core_mac
    prune_locked_queue(rec, rec.synced_words)
    refresh_lathe(machine)
end

function protolathe.on_send_done(ev: LinkServiceSendDonePayload): ()
    local machine = ev.self
    if ev.service ~= tuning.SERVICE or ev.result == "done" or not is_lathe(machine) then
        return
    end
    local rec = find_record(machine)
    if rec == nil then
        return
    end
    clear_sync(rec, true)
    refresh_lathe(machine)
end

function protolathe.install(behavior: Definition): ()
    protolathe.define()
    behavior:handle("entity.initialize.done", { kind = "react" }, protolathe.on_initialize)
    behavior:handle("entity.despawn.done", { kind = "react" }, protolathe.on_despawn)
    behavior:handle("structure.changed", { kind = "react" }, protolathe.on_changed)
    behavior:handle("flow.source.done", { kind = "react" }, protolathe.on_flow_source)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, protolathe.on_use)
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, protolathe.on_act)
    behavior:handle("link.service.reply", { kind = "react" }, protolathe.on_reply)
    sim.handle("link.service.send.done", { kind = "react" }, protolathe.on_send_done)
    sim.handle("link.directory.changed", { kind = "react" }, protolathe.on_directory_changed)
    sim.handle("round.bootstrap", { kind = "react" }, protolathe.reset)
end

core.on_change(on_core_change)

return table.freeze(protolathe)
