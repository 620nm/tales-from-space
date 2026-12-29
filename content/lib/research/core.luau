-- Station research core: attaches `lunatic/tfs:research.station` on init,
-- tracks live cores deterministically (never hashing Handles), advertises
-- addressed service `research.core` on the device network with strict sender
-- and payload validation, and exposes Wave-6 entry points for servers, queues,
-- awards, disks, and the protolathe.
local queue = require("@lib/research/queue")
local tree = require("@lib/research/tree")
local tuning = require("@lib/research/tuning")

local core = {}

export type OpKind =
    "status"
    | "query_unlocked"
    | "unlock"
    | "disk_save"
    | "disk_load"
    | "request"
    | "queue_reorder"
    | "queue_approve"
    | "queue_refuse"

export type DiskOpKind = "disk_save" | "disk_load"

export type DiskOpHandler = (Handle, Handle, DiskOpKind) -> (boolean, string?)

export type Reply = {
    kind: string,
    op: OpKind,
    ok: boolean,
    reason: string?,
    powered: boolean?,
    tree: string?,
    node: string?,
    request_id: number?,
    words: { string }?,
}

type PaymentCallback = (Handle) -> ()
type ChangeCallback = (Handle?) -> ()

type PendingConsoleOp = {
    console_mac: string,
    core_mac: string,
    op: OpKind,
    target_key: string,
    actor: Handle,
    tick: number,
}

core.PROTOTYPE = tuning.CORE_PROTOTYPE
core.SERVICE = tuning.SERVICE
core.REPLY_KIND = tuning.REPLY_KIND
core.STAFF_DEPOSIT_ACTION = tuning.STAFF_DEPOSIT_ACTION

local DEFAULT_CORE_NAME = "research core"
local LAYER_ON = "research_core_on"
local LAYER_NOPOWER = "research_core_nopower"
local LAYER_OPEN = "research_core_open"

local OPS: { [string]: boolean } = {
    status = true,
    query_unlocked = true,
    unlock = true,
    disk_save = true,
    disk_load = true,
    request = true,
    queue_reorder = true,
    queue_approve = true,
    queue_refuse = true,
}
table.freeze(OPS)

local ALLOWED_REQUEST_KEYS: { [string]: boolean } = {
    op = true,
    node = true,
    dept = true,
    request_id = true,
    direction = true,
    reason = true,
}
table.freeze(ALLOWED_REQUEST_KEYS)

local ALLOWED_REASONS: { [string]: boolean } = {
    bad_request = true,
    unreachable = true,
    unpowered = true,
    unauthorized = true,
    rd_queue_only = true,
    dept_denied = true,
    duplicate = true,
    queue_full = true,
    not_found = true,
    invalid_move = true,
    not_attached = true,
    unknown_node = true,
    already_unlocked = true,
    max_rank_reached = true,
    missing_requirement = true,
    insufficient_funds = true,
    group_full = true,
    excluded = true,
    hidden = true,
    no_core = true,
    core_lost = true,
    no_disk = true,
    no_rd_file = true,
    bad_format = true,
    not_writable = true,
    no_store = true,
    too_large = true,
    write_failed = true,
    import_failed = true,
}
table.freeze(ALLOWED_REASONS)

-- Deterministic insertion-ordered core list (never keyed by Handle).
local live_cores: { Handle } = {}
local payment_callbacks: { PaymentCallback } = {}
local change_callbacks: { ChangeCallback } = {}
local before_mutate_callbacks: { ChangeCallback } = {}
local pending_ops: { PendingConsoleOp } = {}
local disk_handler: DiskOpHandler? = nil
local staff_registered = false

local function is_positive_whole(value: unknown): boolean
    if type(value) ~= "number" then
        return false
    end
    local num = value :: number
    return num == num and num > 0 and num < math.huge and num % 1 == 0
end

local function is_valid_node_string(value: unknown): boolean
    if type(value) ~= "string" then
        return false
    end
    local text = value :: string
    return #text >= 1 and #text <= tuning.MAX_NODE_ID_BYTES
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

local function prune_dead_cores(): boolean
    local removed = false
    local write_idx = 1
    for read_idx = 1, #live_cores do
        local entry = live_cores[read_idx]
        if entry.alive then
            if write_idx ~= read_idx then
                live_cores[write_idx] = entry
            end
            write_idx += 1
        else
            removed = true
        end
    end
    for idx = write_idx, #live_cores do
        live_cores[idx] = nil
    end
    return removed
end

local function register_core(entity: Handle): ()
    prune_dead_cores()
    for _, existing in live_cores do
        if existing == entity then
            return
        end
    end
    live_cores[#live_cores + 1] = entity
end

local function notify_change(entity: Handle?): ()
    for _, cb in change_callbacks do
        cb(entity)
    end
end

local function sync_appearance(entity: Handle): ()
    if not entity.alive then
        return
    end
    local layers: { string } = {}
    if entity.state == "open" then
        layers[#layers + 1] = LAYER_OPEN
    end
    if sim.is_powered(entity) then
        layers[#layers + 1] = LAYER_ON
    else
        layers[#layers + 1] = LAYER_NOPOWER
    end
    sim.appearance.set_layers({
        subject = entity,
        layers = layers,
    })
end

local function sync_advertisement(entity: Handle): ()
    if not entity.alive or sim.link_state(entity) == nil then
        return
    end
    if sim.is_powered(entity) then
        sim.link.advertise({
            subject = entity,
            service = tuning.SERVICE,
            name = entity.name or DEFAULT_CORE_NAME,
        })
    else
        sim.link.advertise({
            subject = entity,
        })
    end
end

local function find_sender(core_entity: Handle, mac: string): (Handle?, LinkState?)
    for _, node in sim.query.link_tree(core_entity) do
        if node.alive then
            local state = sim.link_state(node)
            if state ~= nil and state.mac == mac then
                return node, state
            end
        end
    end
    return nil, nil
end

local function prune_stale_ops(now: number): ()
    local max_age = sim.ticks(tuning.PENDING_SECONDS)
    local write_idx = 1
    for read_idx = 1, #pending_ops do
        local entry = pending_ops[read_idx]
        if entry.actor.alive and now - entry.tick <= max_age then
            if write_idx ~= read_idx then
                pending_ops[write_idx] = entry
            end
            write_idx += 1
        end
    end
    for idx = write_idx, #pending_ops do
        pending_ops[idx] = nil
    end
end

local function consume_console_op(
    console_mac: string,
    core_mac: string,
    op: OpKind,
    target_key: string
): Handle?
    local now = sim.tick()
    prune_stale_ops(now)
    for idx = 1, #pending_ops do
        local entry = pending_ops[idx]
        if
            entry.console_mac == console_mac
            and entry.core_mac == core_mac
            and entry.op == op
            and entry.target_key == target_key
        then
            local actor = entry.actor
            for shift = idx, #pending_ops - 1 do
                pending_ops[shift] = pending_ops[shift + 1]
            end
            pending_ops[#pending_ops] = nil
            return actor
        end
    end
    return nil
end

local function clean_words(raw: unknown): { string }?
    if raw == nil then
        return nil
    end
    if type(raw) ~= "table" then
        return nil
    end
    local out: { string } = {}
    for _, item in raw :: { unknown } do
        if type(item) ~= "string" then
            return nil
        end
        local word = item :: string
        if #word >= 1 and #word <= tuning.MAX_NODE_ID_BYTES then
            out[#out + 1] = word
        end
    end
    return out
end

local function handle_staff_deposit(ev: StaffActionPayload): boolean | { refused: string }
    local target = ev.target
    if not core.is_core(target) or target == nil then
        return { refused = tuning.REFUSAL_KEYS.no_core }
    end
    if type(ev.args) ~= "table" then
        return false
    end
    local args = ev.args :: { [string]: unknown }
    local deposited_any = false
    for _, dept in tuning.CURRENCY_ORDER do
        local raw = args[dept]
        if raw ~= nil then
            if not is_positive_whole(raw) then
                return false
            end
            local refusal = core.deposit_points(target, tuning.CURRENCY_IDS[dept], raw :: number)
            if refusal ~= nil then
                return { refused = tuning.REFUSAL_KEYS[refusal] or tuning.REFUSAL_KEYS.no_core }
            end
            deposited_any = true
        end
    end
    return deposited_any
end

function core.is_core(entity: Handle?): boolean
    return entity ~= nil
        and entity.alive
        and (entity.base or entity.prototype) == tuning.CORE_PROTOTYPE
end

function core.has_disk(core_entity: Handle?): boolean
    if not core.is_core(core_entity) or core_entity == nil then
        return false
    end
    local floppy = sim.seat.contents(core_entity, "drive")[1]
    return floppy ~= nil and floppy.alive
end

function core.notify_changed(entity: Handle?): ()
    notify_change(entity)
end

function core.set_disk_handler(handler: DiskOpHandler): ()
    disk_handler = handler
end

function core.tree_id(): string
    return tree.TREE_ID
end

function core.currencies(): { string }
    return tree.CURRENCIES
end

-- Live powered research cores on the round (or matching `site`'s map instance).
function core.reachable_cores(site: TileAddress?): { Handle }
    prune_dead_cores()
    local target_instance = if site ~= nil then site.instance else nil
    local out: { Handle } = {}
    for _, entry in live_cores do
        if entry.alive and sim.is_powered(entry) then
            if target_instance == nil then
                out[#out + 1] = entry
            else
                local tile = entry.tile
                if tile ~= nil and tile.instance == target_instance then
                    out[#out + 1] = entry
                end
            end
        end
    end
    return out
end

-- Find a live, powered, online `research_core` sharing `subject`'s connected
-- device-network tree, picking deterministically by lowest MAC address.
function core.find_on_network(subject: Handle): (Handle?, string?)
    if not subject.alive then
        return nil, nil
    end
    local own = sim.link_state(subject)
    if not is_online_link(own) then
        return nil, nil
    end
    local best_core: Handle? = nil
    local best_mac: string? = nil
    for _, node in sim.query.link_tree(subject) do
        if core.is_core(node) and sim.is_powered(node) then
            local state = sim.link_state(node)
            if is_online_link(state) and state ~= nil then
                if best_mac == nil or state.mac < best_mac then
                    best_core = node
                    best_mac = state.mac
                end
            end
        end
    end
    return best_core, best_mac
end

-- Register a callback invoked after every successful `core.deposit_points`.
function core.on_payment_round(cb: PaymentCallback): ()
    for _, existing in payment_callbacks do
        if existing == cb then
            return
        end
    end
    payment_callbacks[#payment_callbacks + 1] = cb
end

-- Register a listener notified when any core changes state, power, or liveness.
function core.on_change(cb: ChangeCallback): ()
    for _, existing in change_callbacks do
        if existing == cb then
            return
        end
    end
    change_callbacks[#change_callbacks + 1] = cb
end

-- Register a listener invoked right before `sim.unlocks.*` mutates a core.
function core.on_before_mutate(cb: ChangeCallback): ()
    for _, existing in before_mutate_callbacks do
        if existing == cb then
            return
        end
    end
    before_mutate_callbacks[#before_mutate_callbacks + 1] = cb
end

-- Run pre-mutation listeners before queuing `sim.unlocks.*` effects on `entity`.
function core.notify_before_mutate(entity: Handle?): ()
    for _, cb in before_mutate_callbacks do
        cb(entity)
    end
end

-- Single batched point deposit onto a core, firing `on_payment_round` callbacks.
function core.deposit_points(
    core_entity: Handle,
    currency_id: string,
    amount_or_sources: number | { number }
): string?
    if not core.is_core(core_entity) then
        return "not_attached"
    end
    local refusal: UnlockRefusal? = nil
    if type(amount_or_sources) == "number" then
        core.notify_before_mutate(core_entity)
        refusal = sim.unlocks.deposit({
            carrier = core_entity,
            currency = currency_id,
            amount = amount_or_sources,
        })
    elseif type(amount_or_sources) == "table" then
        local list: { number | UnlockDepositSource } = {}
        for _, entry in amount_or_sources do
            list[#list + 1] = entry
        end
        core.notify_before_mutate(core_entity)
        refusal = sim.unlocks.deposit({
            carrier = core_entity,
            currency = currency_id,
            sources = list,
        })
    else
        return "invalid_amount"
    end
    if refusal ~= nil then
        return refusal
    end
    for _, cb in payment_callbacks do
        cb(core_entity)
    end
    notify_change(core_entity)
    return nil
end

function core.holds(core_entity: Handle, word: string): boolean
    if not core.is_core(core_entity) then
        return false
    end
    return sim.unlocks.holds(core_entity, word)
end

-- Deterministically sorted list of grant words currently held by `core_entity`.
function core.unlocked_words(core_entity: Handle): { string }
    if not core.is_core(core_entity) then
        return {}
    end
    local view = sim.unlocks.read(core_entity, tree.TREE_ID)
    if view == nil then
        return {}
    end
    local out: { string } = {}
    for _, word in view.grants do
        out[#out + 1] = word
    end
    table.sort(out)
    return out
end

-- Attempt a direct unlock on `core_entity` by `actor`: requires live powered
-- core and `station.research_director` access.
function core.try_unlock(
    core_entity: Handle,
    actor: Handle,
    node_id: string
): (boolean, string?)
    if not core.is_core(core_entity) then
        return false, "not_attached"
    end
    if not sim.is_powered(core_entity) then
        return false, "unpowered"
    end
    if not actor.alive or queue.is_silicon(actor) then
        return false, "unauthorized"
    end
    if not sim.access.check({ actor = actor, requires = tuning.RD_ACCESS }).allowed then
        return false, "unauthorized"
    end
    if not is_valid_node_string(node_id) then
        return false, "unknown_node"
    end
    core.notify_before_mutate(core_entity)
    local refusal = sim.unlocks.unlock({
        carrier = core_entity,
        tree = tree.TREE_ID,
        node = node_id,
        perspective = tree.VIEWER_PERSPECTIVE,
    })
    if refusal ~= nil then
        return false, refusal
    end
    queue.reconcile_core(core_entity)
    notify_change(core_entity)
    return true, nil
end

-- Bind a single-use console authorization for `on_delivery` verification.
function core.authorize_console_op(
    console_mac: string,
    core_mac: string,
    op: OpKind,
    target_key: string,
    actor: Handle
): ()
    local now = sim.tick()
    prune_stale_ops(now)
    core.clear_console_op(console_mac)
    pending_ops[#pending_ops + 1] = {
        console_mac = console_mac,
        core_mac = core_mac,
        op = op,
        target_key = target_key,
        actor = actor,
        tick = now,
    }
end

function core.clear_console_op(console_mac: string): ()
    local write_idx = 1
    for read_idx = 1, #pending_ops do
        local entry = pending_ops[read_idx]
        if entry.console_mac ~= console_mac then
            if write_idx ~= read_idx then
                pending_ops[write_idx] = entry
            end
            write_idx += 1
        end
    end
    for idx = write_idx, #pending_ops do
        pending_ops[idx] = nil
    end
end

-- Bind a single-use console unlock authorization for `on_delivery` verification.
function core.authorize_console_unlock(
    console_mac: string,
    core_mac: string,
    node_id: string,
    actor: Handle
): ()
    core.authorize_console_op(console_mac, core_mac, "unlock", node_id, actor)
end

-- Bind a single-use console disk save/load authorization for `on_delivery`.
function core.authorize_console_disk(
    console_mac: string,
    core_mac: string,
    op: DiskOpKind,
    actor: Handle
): ()
    core.authorize_console_op(console_mac, core_mac, op, op, actor)
end

function core.clear_console_unlock(console_mac: string): ()
    core.clear_console_op(console_mac)
end

-- Validate addressed `research.core` request payload; rejects any extra keys.
function core.valid_request(payload: unknown): boolean
    if type(payload) ~= "table" then
        return false
    end
    local fields = payload :: { [unknown]: unknown }
    for key in fields do
        if type(key) ~= "string" or not ALLOWED_REQUEST_KEYS[key] then
            return false
        end
    end
    local op = fields.op
    if type(op) ~= "string" or not OPS[op] then
        return false
    end
    if op == "unlock" then
        return is_valid_node_string(fields.node)
            and fields.dept == nil
            and fields.request_id == nil
            and fields.direction == nil
            and fields.reason == nil
    end
    if op == "request" then
        return is_valid_node_string(fields.node)
            and queue.is_valid_dept(fields.dept)
            and fields.request_id == nil
            and fields.direction == nil
            and fields.reason == nil
    end
    if op == "queue_reorder" then
        return is_positive_whole(fields.request_id)
            and (fields.direction == "up" or fields.direction == "down")
            and fields.node == nil
            and fields.dept == nil
            and fields.reason == nil
    end
    if op == "queue_approve" then
        return is_positive_whole(fields.request_id)
            and fields.node == nil
            and fields.dept == nil
            and fields.direction == nil
            and fields.reason == nil
    end
    if op == "queue_refuse" then
        local reason_ok = fields.reason == nil
            or (type(fields.reason) == "string" and #(fields.reason :: string) <= tuning.MAX_REASON_BYTES)
        return is_positive_whole(fields.request_id)
            and reason_ok
            and fields.node == nil
            and fields.dept == nil
            and fields.direction == nil
    end
    return fields.node == nil
        and fields.dept == nil
        and fields.request_id == nil
        and fields.direction == nil
        and fields.reason == nil
end

-- Sanitize a `research.status` service reply into fresh plain data, or nil.
function core.sanitize_reply(payload: unknown): Reply?
    if type(payload) ~= "table" then
        return nil
    end
    local fields = payload :: { [string]: unknown }
    local op = fields.op
    if
        fields.kind ~= tuning.REPLY_KIND
        or type(op) ~= "string"
        or not OPS[op]
        or type(fields.ok) ~= "boolean"
    then
        return nil
    end
    local reason = fields.reason
    if reason ~= nil and (type(reason) ~= "string" or not ALLOWED_REASONS[reason]) then
        return nil
    end
    local node = fields.node
    if node ~= nil and not is_valid_node_string(node) then
        return nil
    end
    local request_id = fields.request_id
    if request_id ~= nil and not is_positive_whole(request_id) then
        return nil
    end
    local words: { string }? = nil
    if fields.words ~= nil then
        words = clean_words(fields.words)
        if words == nil then
            return nil
        end
    end
    return {
        kind = tuning.REPLY_KIND,
        op = op :: OpKind,
        ok = fields.ok :: boolean,
        reason = reason :: string?,
        powered = if type(fields.powered) == "boolean" then fields.powered else nil,
        tree = if type(fields.tree) == "string" then fields.tree else nil,
        node = node :: string?,
        request_id = request_id :: number?,
        words = words,
    }
end

function core.reset(): ()
    table.clear(live_cores)
    table.clear(pending_ops)
end

function core.on_initialize(ev: EntityInitializeDonePayload): ()
    local entity = ev.entity
    if not core.is_core(entity) then
        return
    end
    register_core(entity)
    sim.unlocks.attach({
        carrier = entity,
        tree = tree.TREE_ID,
    })
    sync_appearance(entity)
    sync_advertisement(entity)
    notify_change(entity)
end

function core.on_despawn(ev: EntityDespawnDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    if prune_dead_cores() then
        notify_change(nil)
    end
end

function core.on_changed(ev: StructureChangedPayload): ()
    local entity = ev.structure
    if not core.is_core(entity) then
        return
    end
    sync_appearance(entity)
    sync_advertisement(entity)
    notify_change(entity)
end

function core.on_flow_source(ev: FlowSourceDonePayload): ()
    local entity = ev.subject
    if not core.is_core(entity) then
        return
    end
    sync_appearance(entity)
    sync_advertisement(entity)
    notify_change(entity)
end

function core.on_directory_changed(): ()
    local removed = prune_dead_cores()
    for _, entity in live_cores do
        sync_advertisement(entity)
    end
    if removed then
        notify_change(nil)
    end
end

-- Addressed `research.core` service handler on the core entity.
function core.on_delivery(ev: LinkServiceDeliveryPayload): ()
    local entity = ev.self
    if ev.service ~= tuning.SERVICE or not core.is_core(entity) then
        return
    end
    local payload: unknown = ev.payload
    local op: OpKind = "status"
    if type(payload) == "table" then
        local asked = (payload :: { [string]: unknown }).op
        if type(asked) == "string" and OPS[asked] then
            op = asked :: OpKind
        end
    end
    local correlation = ev.reply
    local function reply(
        ok: boolean,
        reason: string?,
        node_id: string?,
        words: { string }?,
        request_id: number?
    ): ()
        if correlation == nil then
            return
        end
        local body: { [string]: unknown } = {
            kind = tuning.REPLY_KIND,
            op = op,
            ok = ok,
            reason = reason,
            powered = sim.is_powered(entity),
            tree = tree.TREE_ID,
        }
        if node_id ~= nil then
            body.node = node_id
        end
        if words ~= nil then
            body.words = words
        end
        if request_id ~= nil then
            body.request_id = request_id
        end
        sim.link.reply({
            subject = entity,
            correlation = correlation,
            payload = body,
        })
    end
    if not sim.is_powered(entity) then
        reply(false, "unpowered", nil, nil, nil)
        return
    end
    local own = sim.link_state(entity)
    if not is_online_link(own) or own == nil or ev.from == own.mac then
        reply(false, "unreachable", nil, nil, nil)
        return
    end
    local sender, sender_state = find_sender(entity, ev.from)
    if sender == nil or not is_online_link(sender_state) then
        reply(false, "unreachable", nil, nil, nil)
        return
    end
    if not core.valid_request(payload) then
        reply(false, "bad_request", nil, nil, nil)
        return
    end
    local request = payload :: {
        op: OpKind,
        node: string?,
        dept: string?,
        request_id: number?,
        direction: queue.ReorderDirection?,
        reason: string?,
    }
    if request.op == "status" then
        reply(true, nil, nil, nil, nil)
        return
    end
    if request.op == "query_unlocked" then
        reply(true, nil, nil, core.unlocked_words(entity), nil)
        return
    end
    -- Mutating ops require a live `research_console` sender backed by a single-use actor auth.
    local sender_proto = sender.base or sender.prototype
    if sender_proto ~= tuning.CONSOLE_PROTOTYPE then
        reply(false, "unauthorized", request.node, nil, request.request_id)
        return
    end
    local target_key: string? = nil
    if request.op == "disk_save" or request.op == "disk_load" then
        target_key = request.op
    elseif request.op == "unlock" and request.node ~= nil then
        target_key = request.node
    elseif request.op == "request" and request.dept ~= nil and request.node ~= nil then
        target_key = request.dept .. ":" .. request.node
    elseif
        request.op == "queue_reorder"
        and request.request_id ~= nil
        and request.direction ~= nil
    then
        target_key = tostring(request.request_id) .. ":" .. request.direction
    elseif
        (request.op == "queue_approve" or request.op == "queue_refuse")
        and request.request_id ~= nil
    then
        target_key = tostring(request.request_id)
    end
    if target_key == nil then
        reply(false, "bad_request", request.node, nil, request.request_id)
        return
    end
    local actor = consume_console_op(ev.from, own.mac, request.op, target_key)
    if actor == nil or not actor.alive or not sim.entity.in_reach(actor, sender, actor) then
        reply(false, "unauthorized", request.node, nil, request.request_id)
        return
    end
    if request.op == "disk_save" or request.op == "disk_load" then
        local handler = disk_handler
        if handler == nil then
            reply(false, "unreachable", nil, nil, nil)
            return
        end
        local ok, refusal = handler(entity, actor, request.op :: DiskOpKind)
        reply(ok, refusal, nil, nil, nil)
        return
    end
    if request.op == "unlock" and request.node ~= nil then
        local ok, refusal = core.try_unlock(entity, actor, request.node)
        reply(ok, refusal, request.node, nil, nil)
        return
    end
    if request.op == "request" and request.dept ~= nil and request.node ~= nil then
        local ok, refusal, req_id = queue.file_request(entity, actor, request.dept, request.node)
        reply(ok, refusal, request.node, nil, req_id)
        return
    end
    if
        request.op == "queue_reorder"
        and request.request_id ~= nil
        and request.direction ~= nil
    then
        local ok, refusal = queue.reorder(entity, actor, request.request_id, request.direction)
        reply(ok, refusal, nil, nil, request.request_id)
        return
    end
    if request.op == "queue_approve" and request.request_id ~= nil then
        local ok, refusal = queue.approve(entity, actor, request.request_id)
        reply(ok, refusal, nil, nil, request.request_id)
        return
    end
    if request.op == "queue_refuse" and request.request_id ~= nil then
        local ok, refusal = queue.refuse(entity, actor, request.request_id, request.reason)
        reply(ok, refusal, nil, nil, request.request_id)
        return
    end
    reply(false, "bad_request", request.node, nil, request.request_id)
end

-- Register pack staff action `lunatic/tfs:research_deposit`, queue fields, and shared messages.
function core.define(): ()
    tree.define_messages()
    queue.define()
    if staff_registered then
        return
    end
    staff_registered = true
    local deposit_action = sim.define("staff_action", tuning.STAFF_DEPOSIT_ACTION, {
        requires = tuning.STAFF_DEPOSIT_REQUIRES,
        label_key = tuning.CONSOLE_KEYS.balances,
        description_key = tuning.CONSOLE_KEYS.core_label,
        group = "research",
        confirm = false,
        target = "entity",
        args = {
            general = { type = "number", optional = true },
            engineering = { type = "number", optional = true },
            medical = { type = "number", optional = true },
            security = { type = "number", optional = true },
            supply = { type = "number", optional = true },
            science = { type = "number", optional = true },
        },
    })
    deposit_action:handle("staff.action", { kind = "replace" }, handle_staff_deposit)
end

-- Bind all `research_core` prototype and global handlers onto `behavior`.
function core.install(behavior: Definition): ()
    core.define()
    behavior:handle("entity.initialize.done", { kind = "react" }, core.on_initialize)
    behavior:handle("entity.despawn.done", { kind = "react" }, core.on_despawn)
    behavior:handle("structure.changed", { kind = "react" }, core.on_changed)
    behavior:handle("flow.source.done", { kind = "react" }, core.on_flow_source)
    behavior:handle("link.service.delivery", { kind = "react" }, core.on_delivery)
    sim.handle("link.directory.changed", { kind = "react" }, core.on_directory_changed)
    sim.handle("round.bootstrap", { kind = "react" }, core.reset)
end

-- Lifecycle aliases matching `core.install` naming conventions.
core.on_init = core.on_initialize
core.on_removed = core.on_despawn
core.on_power_changed = core.on_flow_source
core.on_service_delivery = core.on_delivery
core.on_round_bootstrap = core.reset

-- Work the request queue automatically after every payment round and propagate queue changes.
core.on_payment_round(queue.process_core)
queue.on_change(notify_change)

return table.freeze(core)
