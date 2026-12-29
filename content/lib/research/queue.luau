-- Station research request queue stored wholesale on `research_core` as a
-- server entity-field list (`<=256` entries), worked after every payment round
-- with head-of-line general-point protection, unmet-prerequisite tracking,
-- choice-group auto-close, and RD-only (non-silicon) reorder/approve/refuse.
local connected_clients = require("@lib/connected_clients")
local join_board = require("@lib/crew/join_board")
local palette = require("@lib/colors/palette")
local tree = require("@lib/research/tree")
local tuning = require("@lib/research/tuning")
local ui_label = require("@lib/ui_label")

local queue = {}

export type QueueStatus = "pending" | "waiting" | "refused" | "closed" | "unlocked"
export type ReorderDirection = "up" | "down"

export type QueueEntry = {
    id: number,
    node: string,
    dept: tuning.DepartmentKey,
    requester: string,
    status: QueueStatus,
    approved: boolean,
    reason: string?,
    missing: string?,
}

export type QueueEntryView = {
    read id: number,
    read node: string,
    read node_label: ui_label.PackLabel,
    read dept: tuning.DepartmentKey,
    read dept_hex: string,
    read dept_label: ui_label.PackLabel,
    read requester: string,
    read status: QueueStatus,
    read status_label: ui_label.PackLabel,
    read approved: boolean,
    read reason: string?,
    read reason_label: ui_label.PackLabel?,
    read missing: { string }?,
    read missing_labels: { ui_label.PackLabel }?,
    read active_index: number?,
    read active_count: number?,
}

type ChangeCallback = (Handle) -> ()

queue.FIELD = tuning.QUEUE_FIELD
queue.SEQ_FIELD = tuning.QUEUE_SEQ_FIELD
queue.MAX_ENTRIES = tuning.QUEUE_MAX_ENTRIES
queue.MAX_ACTIVE = tuning.QUEUE_MAX_ACTIVE
queue.MAX_SETTLED = tuning.QUEUE_MAX_SETTLED

local SILICON_PLANS: { [string]: boolean } = {
    android = true,
    android_shell = true,
    station_ai = true,
}
table.freeze(SILICON_PLANS)
local VALID_DEPTS: { [string]: boolean } = {
    general = true,
    engineering = true,
    medical = true,
    security = true,
    supply = true,
    science = true,
}
table.freeze(VALID_DEPTS)
local VALID_STATUSES: { [string]: boolean } = {
    pending = true,
    waiting = true,
    refused = true,
    closed = true,
    unlocked = true,
}
table.freeze(VALID_STATUSES)
local STATUS_LABELS: { [string]: ui_label.PackLabel } = {
    pending = ui_label.pack(tuning.QUEUE_KEYS.status_pending),
    waiting = ui_label.pack(tuning.QUEUE_KEYS.status_waiting),
    refused = ui_label.pack(tuning.QUEUE_KEYS.status_refused),
    closed = ui_label.pack(tuning.QUEUE_KEYS.status_closed),
    unlocked = ui_label.pack(tuning.QUEUE_KEYS.status_unlocked),
}
table.freeze(STATUS_LABELS)
local DEPT_LABELS: { [string]: ui_label.PackLabel } = {
    general = ui_label.pack("lunatic/tfs:research.dept.general"),
    engineering = ui_label.pack("lunatic/tfs:research.dept.engineering"),
    medical = ui_label.pack("lunatic/tfs:research.dept.medical"),
    security = ui_label.pack("lunatic/tfs:research.dept.security"),
    supply = ui_label.pack("lunatic/tfs:research.dept.supply"),
    science = ui_label.pack("lunatic/tfs:research.dept.science"),
}
table.freeze(DEPT_LABELS)
local KNOWN_REASON_LABELS: { [string]: ui_label.PackLabel } = {
    [tuning.QUEUE_KEYS.reason_excluded] = ui_label.pack(tuning.QUEUE_KEYS.reason_excluded),
    [tuning.QUEUE_KEYS.reason_missing_requirement] = ui_label.pack(tuning.QUEUE_KEYS.reason_missing_requirement),
    [tuning.QUEUE_KEYS.reason_insufficient_funds] = ui_label.pack(tuning.QUEUE_KEYS.reason_insufficient_funds),
    [tuning.QUEUE_KEYS.reason_holding_general] = ui_label.pack(tuning.QUEUE_KEYS.reason_holding_general),
    [tuning.QUEUE_KEYS.reason_refused] = ui_label.pack(tuning.QUEUE_KEYS.reason_refused),
}
table.freeze(KNOWN_REASON_LABELS)

local VIEW_REQUIREMENT: AccessRequirementSpec = { any = tuning.VIEW_ACCESS }

local function dept_requirement(dept_word: string): AccessRequirementSpec
    local list: { string } = { dept_word, tuning.RD_ACCESS }
    table.freeze(list)
    local req: AccessRequirementSpec = { any = list }
    return req
end

local DEPT_REQUIREMENTS: { [string]: AccessRequirementSpec } = {
    general = VIEW_REQUIREMENT,
    engineering = dept_requirement(tuning.DEPT_ACCESS.engineering),
    medical = dept_requirement(tuning.DEPT_ACCESS.medical),
    security = dept_requirement(tuning.DEPT_ACCESS.security),
    supply = dept_requirement(tuning.DEPT_ACCESS.supply),
    science = dept_requirement(tuning.DEPT_ACCESS.science),
}
table.freeze(DEPT_REQUIREMENTS)

local fields_defined = false
local change_callbacks: { ChangeCallback } = {}

local function is_core(entity: Handle?): boolean
    return entity ~= nil
        and entity.alive
        and (entity.base or entity.prototype) == tuning.CORE_PROTOTYPE
end

local function is_positive_whole(value: unknown): boolean
    if type(value) ~= "number" then
        return false
    end
    local num = value :: number
    return num == num and num >= 1 and num < math.huge and num % 1 == 0
end

local function is_active_status(status: QueueStatus): boolean
    return status == "pending" or status == "waiting"
end

-- Truncate `text` to at most `max_bytes` without splitting a UTF-8 codepoint.
local function truncate_utf8(text: string, max_bytes: number): string
    if #text <= max_bytes then
        return text
    end
    local cut = max_bytes
    while cut > 0 do
        local byte = string.byte(text, cut + 1)
        if byte == nil or byte < 128 or byte >= 192 then
            break
        end
        cut -= 1
    end
    return string.sub(text, 1, cut)
end

local function notify_change(core_entity: Handle): ()
    for _, cb in change_callbacks do
        cb(core_entity)
    end
end

local function live_body_and_mind(actor: Handle?): (Handle?, Mind?)
    if actor == nil or not actor.alive or sim.body.read(actor) == nil then
        return nil, nil
    end
    return actor, actor.mind
end

local function record_ledger(kind: string, fields: { [string]: unknown }): ()
    sim.ledger.record({ kind = kind, fields = fields })
end

-- Strip control characters, collapse whitespace, and cap text cleanly.
local function sanitize_text(raw: unknown, max_bytes: number): string?
    if type(raw) ~= "string" then
        return nil
    end
    local text = raw :: string
    local chunks: { string } = {}
    local in_space = true
    for idx = 1, #text do
        local byte = string.byte(text, idx)
        if byte == nil then
            break
        end
        if byte < 32 or byte == 127 or byte == 32 then
            if not in_space then
                chunks[#chunks + 1] = " "
                in_space = true
            end
        else
            chunks[#chunks + 1] = string.char(byte)
            in_space = false
        end
    end
    if #chunks > 0 and chunks[#chunks] == " " then
        chunks[#chunks] = nil
    end
    if #chunks == 0 then
        return nil
    end
    local clean = truncate_utf8(table.concat(chunks), max_bytes)
    while #clean > 0 and string.byte(clean, #clean) == 32 do
        clean = string.sub(clean, 1, #clean - 1)
    end
    return if clean == "" then nil else clean
end

local function resolve_requester(actor: Handle, dept: tuning.DepartmentKey): string
    local resolved = connected_clients.resolve_actor_name(actor, nil)
    local raw = if resolved ~= nil and resolved ~= ""
        then resolved
        elseif actor.name ~= nil and actor.name ~= "" then actor.name
        else dept
    return sanitize_text(raw, tuning.MAX_REQUESTER_BYTES) or dept
end

local function extract_missing_nodes(quote: UnlockQuoteView): { string }
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    for _, req in quote.missing_requirements do
        for _, target in req.missing_targets do
            local name = target.node or target.group
            if name ~= nil and name ~= "" and not seen[name] then
                seen[name] = true
                out[#out + 1] = name
            end
        end
    end
    table.sort(out)
    return out
end

local function encode_missing(nodes: { string }): string?
    if #nodes == 0 then
        return nil
    end
    local parts: { string } = {}
    local used = 0
    for _, node_id in nodes do
        local sep = if #parts > 0 then 1 else 0
        if used + sep + #node_id <= tuning.MAX_MISSING_BYTES then
            parts[#parts + 1] = node_id
            used += sep + #node_id
        end
    end
    return if #parts == 0 then nil else table.concat(parts, ",")
end

local function decode_missing(raw: string?): { string }?
    if raw == nil or raw == "" then
        return nil
    end
    local out: { string } = {}
    local start_idx = 1
    while start_idx <= #raw do
        local comma = string.find(raw, ",", start_idx, true)
        local part = if comma == nil then string.sub(raw, start_idx) else string.sub(raw, start_idx, comma - 1)
        if part ~= "" then
            out[#out + 1] = part
        end
        if comma == nil then
            break
        end
        start_idx = comma + 1
    end
    return if #out == 0 then nil else out
end

local function quote_uses_general(quote: UnlockQuoteView): boolean
    local general_id = tuning.CURRENCY_IDS.general
    for _, line in quote.payments do
        if line.currency == general_id and line.amount > 0 then
            return true
        end
    end
    return false
end

local function set_entry_state(
    entry: QueueEntry,
    status: QueueStatus,
    reason: string?,
    missing: string?
): boolean
    if entry.status == status and entry.reason == reason and entry.missing == missing then
        return false
    end
    entry.status = status
    entry.reason = reason
    entry.missing = missing
    return true
end

local function read_entries_raw(core_entity: Handle): { QueueEntry }
    local stored: unknown = sim.field.get(core_entity, tuning.QUEUE_FIELD)
    local out: { QueueEntry } = {}
    if type(stored) ~= "table" then
        return out
    end
    for _, raw in stored :: { unknown } do
        if type(raw) == "table" then
            local rec = raw :: { [string]: unknown }
            if
                is_positive_whole(rec.id)
                and type(rec.node) == "string"
                and tree.has_node(rec.node)
                and type(rec.dept) == "string"
                and VALID_DEPTS[rec.dept]
                and type(rec.requester) == "string"
                and type(rec.status) == "string"
                and VALID_STATUSES[rec.status]
                and type(rec.approved) == "boolean"
            then
                out[#out + 1] = {
                    id = rec.id :: number,
                    node = rec.node :: string,
                    dept = rec.dept :: tuning.DepartmentKey,
                    requester = rec.requester :: string,
                    status = rec.status :: QueueStatus,
                    approved = rec.approved :: boolean,
                    reason = if type(rec.reason) == "string" and rec.reason ~= "" then rec.reason else nil,
                    missing = if type(rec.missing) == "string" and rec.missing ~= "" then rec.missing else nil,
                }
            end
        end
    end
    return out
end

-- Partition active entries (exact queue order) ahead of bounded settled outcomes.
local function compact_entries(entries: { QueueEntry }): { QueueEntry }
    local active: { QueueEntry } = {}
    local settled: { QueueEntry } = {}
    for _, entry in entries do
        if is_active_status(entry.status) then
            active[#active + 1] = entry
        else
            settled[#settled + 1] = entry
        end
    end
    local room = tuning.QUEUE_MAX_ENTRIES - #active
    if room < 0 then
        room = 0
    end
    local max_settled = if tuning.QUEUE_MAX_SETTLED < room then tuning.QUEUE_MAX_SETTLED else room
    local out: { QueueEntry } = {}
    for _, entry in active do
        if #out < tuning.QUEUE_MAX_ENTRIES then
            out[#out + 1] = entry
        end
    end
    local start_settled = #settled - max_settled + 1
    if start_settled < 1 then
        start_settled = 1
    end
    for idx = start_settled, #settled do
        out[#out + 1] = settled[idx]
    end
    return out
end

-- Wholesale replace the list entity field (never `sim.field.patch` on lists).
local function save_entries(core_entity: Handle, entries: { QueueEntry }): EntityFieldRefusal?
    local compacted = compact_entries(entries)
    local payload: { [number]: { [string]: unknown } } = {}
    for idx, entry in compacted do
        local row: { [string]: unknown } = {
            id = entry.id,
            node = entry.node,
            dept = entry.dept,
            requester = truncate_utf8(entry.requester, tuning.MAX_REQUESTER_BYTES),
            status = entry.status,
            approved = entry.approved,
        }
        if entry.reason ~= nil and entry.reason ~= "" then
            row.reason = truncate_utf8(entry.reason, tuning.MAX_REASON_BYTES)
        end
        if entry.missing ~= nil and entry.missing ~= "" then
            row.missing = truncate_utf8(entry.missing, tuning.MAX_MISSING_BYTES)
        end
        payload[idx] = row
    end
    return sim.field.set({
        entity = core_entity,
        key = tuning.QUEUE_FIELD,
        value = payload,
    })
end

local function next_request_id(core_entity: Handle, entries: { QueueEntry }): number
    local seq = 0
    local stored: unknown = sim.field.get(core_entity, tuning.QUEUE_SEQ_FIELD)
    if type(stored) == "number" then
        local num = stored :: number
        if num == num and num >= 0 and num < math.huge and num % 1 == 0 then
            seq = num
        end
    end
    for _, entry in entries do
        if entry.id > seq then
            seq = entry.id
        end
    end
    local next_id = seq + 1
    sim.field.set({ entity = core_entity, key = tuning.QUEUE_SEQ_FIELD, value = next_id })
    return next_id
end

local function find_active_entry(entries: { QueueEntry }, request_id: number): (number?, number)
    local active_count = 0
    local found: number? = nil
    for idx, entry in entries do
        if is_active_status(entry.status) then
            active_count += 1
            if entry.id == request_id then
                found = idx
            end
        end
    end
    return found, active_count
end

local function is_silicon(actor: Handle?): boolean
    if actor == nil or not actor.alive then
        return false
    end
    if connected_clients.actor_is_silicon(actor) then
        return true
    end
    local body = sim.body.read(actor)
    return body ~= nil and SILICON_PLANS[body.plan] == true
end

local function can_manage(actor: Handle?): boolean
    if actor == nil or not actor.alive or is_silicon(actor) then
        return false
    end
    return sim.access.check({ actor = actor, requires = tuning.RD_ACCESS }).allowed
end

local function validate_rd_mutation(
    core_entity: Handle,
    actor: Handle,
    request_id: number
): string?
    if not is_core(core_entity) then
        return "not_attached"
    end
    if not sim.is_powered(core_entity) then
        return "unpowered"
    end
    if not can_manage(actor) then
        return "rd_queue_only"
    end
    if not is_positive_whole(request_id) then
        return "bad_request"
    end
    return nil
end

-- Run a bounded fixed-point pass over active queue entries in strict order.
local function run_pass(core_entity: Handle, allow_unlock: boolean): ()
    if not is_core(core_entity) or (allow_unlock and not sim.is_powered(core_entity)) then
        return
    end
    local entries = compact_entries(read_entries_raw(core_entity))
    if #entries == 0 then
        return
    end

    local changed = false
    local max_passes = if allow_unlock then #entries + 1 else 1
    for _pass = 1, max_passes do
        local unlocked_this_pass = false
        local hold_general = false

        for _, entry in entries do
            if is_active_status(entry.status) then
                local quote = sim.unlocks.quote(core_entity, tree.TREE_ID, entry.node, tree.VIEWER_PERSPECTIVE)
                if quote.refusal == "already_unlocked" or quote.refusal == "max_rank_reached" then
                    changed = set_entry_state(entry, "unlocked", nil, nil) or changed
                    record_ledger(tuning.LEDGER_KINDS.fulfilled, {
                        core = core_entity,
                        request_id = entry.id,
                        node = entry.node,
                        dept = entry.dept,
                        auto = false,
                    })
                elseif quote.refusal == "excluded" or quote.refusal == "group_full" then
                    changed = set_entry_state(entry, "closed", tuning.QUEUE_KEYS.reason_excluded, nil) or changed
                    record_ledger(tuning.LEDGER_KINDS.closed, {
                        core = core_entity,
                        request_id = entry.id,
                        node = entry.node,
                        reason = tuning.QUEUE_KEYS.reason_excluded,
                    })
                elseif quote.refusal == "missing_requirement" then
                    -- Unmet prereqs wait without setting `hold_general` or blocking later entries.
                    local missing_str = encode_missing(extract_missing_nodes(quote))
                    changed = set_entry_state(
                        entry,
                        "waiting",
                        tuning.QUEUE_KEYS.reason_missing_requirement,
                        missing_str
                    ) or changed
                elseif quote.refusal == "insufficient_funds" then
                    local next_reason = if not hold_general
                        then tuning.QUEUE_KEYS.reason_insufficient_funds
                        else tuning.QUEUE_KEYS.reason_holding_general
                    hold_general = true
                    changed = set_entry_state(entry, "pending", next_reason, nil) or changed
                elseif quote.ok then
                    if not allow_unlock then
                        changed = set_entry_state(entry, "pending", nil, nil) or changed
                    elseif hold_general and quote_uses_general(quote) then
                        changed = set_entry_state(
                            entry,
                            "pending",
                            tuning.QUEUE_KEYS.reason_holding_general,
                            nil
                        ) or changed
                    else
                        local refusal = sim.unlocks.unlock({
                            carrier = core_entity,
                            tree = tree.TREE_ID,
                            node = entry.node,
                            perspective = tree.VIEWER_PERSPECTIVE,
                        })
                        if refusal == nil then
                            changed = set_entry_state(entry, "unlocked", nil, nil) or changed
                            unlocked_this_pass = true
                            record_ledger(tuning.LEDGER_KINDS.fulfilled, {
                                core = core_entity,
                                request_id = entry.id,
                                node = entry.node,
                                dept = entry.dept,
                                auto = true,
                            })
                        elseif refusal == "already_unlocked" or refusal == "max_rank_reached" then
                            changed = set_entry_state(entry, "unlocked", nil, nil) or changed
                            record_ledger(tuning.LEDGER_KINDS.fulfilled, {
                                core = core_entity,
                                request_id = entry.id,
                                node = entry.node,
                                dept = entry.dept,
                                auto = false,
                            })
                        elseif refusal == "excluded" or refusal == "group_full" then
                            changed = set_entry_state(
                                entry,
                                "closed",
                                tuning.QUEUE_KEYS.reason_excluded,
                                nil
                            ) or changed
                            record_ledger(tuning.LEDGER_KINDS.closed, {
                                core = core_entity,
                                request_id = entry.id,
                                node = entry.node,
                                reason = tuning.QUEUE_KEYS.reason_excluded,
                            })
                        elseif refusal == "insufficient_funds" then
                            hold_general = true
                            changed = set_entry_state(
                                entry,
                                "pending",
                                tuning.QUEUE_KEYS.reason_insufficient_funds,
                                nil
                            ) or changed
                        end
                    end
                else
                    changed = set_entry_state(entry, "closed", tuning.QUEUE_KEYS.reason_excluded, nil) or changed
                    record_ledger(tuning.LEDGER_KINDS.closed, {
                        core = core_entity,
                        request_id = entry.id,
                        node = entry.node,
                        reason = tuning.QUEUE_KEYS.reason_excluded,
                    })
                end
            end
        end

        if not unlocked_this_pass then
            break
        end
    end

    if changed then
        save_entries(core_entity, entries)
        notify_change(core_entity)
    end
end

-- Declare the server-side entity fields for the queue list and monotonic id.
function queue.define(): ()
    if fields_defined then
        return
    end
    fields_defined = true
    sim.define("entity_field", tuning.QUEUE_FIELD, {
        schema = {
            kind = "list",
            max_len = tuning.QUEUE_MAX_ENTRIES,
            item = {
                kind = "record",
                fields = {
                    id = "int",
                    node = { kind = "str", max_bytes = tuning.MAX_NODE_ID_BYTES },
                    dept = {
                        kind = "enum",
                        values = { "general", "engineering", "medical", "security", "supply", "science" },
                    },
                    requester = { kind = "str", max_bytes = tuning.MAX_REQUESTER_BYTES },
                    status = {
                        kind = "enum",
                        values = { "pending", "waiting", "refused", "closed", "unlocked" },
                    },
                    approved = "bool",
                    reason = { kind = "str", optional = true, max_bytes = tuning.MAX_REASON_BYTES },
                    missing = { kind = "str", optional = true, max_bytes = tuning.MAX_MISSING_BYTES },
                },
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", tuning.QUEUE_SEQ_FIELD, {
        schema = "int",
        replicate = "server",
    })
end

function queue.on_change(cb: ChangeCallback): ()
    for _, existing in change_callbacks do
        if existing == cb then
            return
        end
    end
    change_callbacks[#change_callbacks + 1] = cb
end

function queue.is_valid_dept(value: unknown): boolean
    return type(value) == "string" and VALID_DEPTS[value] == true
end

function queue.is_silicon_plan(plan: unknown): boolean
    return type(plan) == "string" and SILICON_PLANS[plan] == true
end

-- Explicitly identify silicon actors (tags or body plan) to block RD bypasses.
function queue.is_silicon(actor: Handle?): boolean
    return is_silicon(actor)
end

-- RD queue management authority: requires `station.research_director` directly
-- via `sim.access.check` and explicitly refuses silicon units.
function queue.can_manage(actor: Handle?): boolean
    return can_manage(actor)
end

-- Whether `actor` holds access to file a request under `dept`.
function queue.can_request_dept(actor: Handle?, dept: string): boolean
    if actor == nil or not actor.alive then
        return false
    end
    local requirement = DEPT_REQUIREMENTS[dept]
    if requirement == nil then
        return false
    end
    return sim.access.check({ actor = actor, requires = requirement }).allowed
end

-- Ordered list of research departments `actor` may file requests for.
function queue.requestable_depts(actor: Handle?): { tuning.DepartmentKey }
    local out: { tuning.DepartmentKey } = {}
    if actor == nil or not actor.alive then
        return out
    end
    for _, dept in tuning.CURRENCY_ORDER do
        if queue.can_request_dept(actor, dept) then
            out[#out + 1] = dept
        end
    end
    return out
end

-- Whether an active, living, non-silicon Research Director is on the round.
function queue.rd_present(): boolean
    for _, mind in sim.query.minds({ current = true }) do
        local player = mind.player
        local body = if player ~= nil then player.body else nil
        if body ~= nil and body.alive and not queue.is_silicon(body) then
            local state = sim.body.read(body)
            if state ~= nil and state.animate and state.controllable then
                local role = join_board.role_of(mind)
                if role == "research_director" then
                    return true
                end
                if
                    role == nil
                    and sim.access.check({ actor = body, requires = tuning.RD_ACCESS }).allowed
                    and not sim.access.check({ actor = body, requires = tuning.COMMAND_ACCESS }).allowed
                then
                    return true
                end
            end
        end
    end
    return false
end

-- Strip control characters, collapse whitespace, and cap refusal text cleanly.
function queue.sanitize_reason(raw: unknown): string?
    return sanitize_text(raw, tuning.MAX_REASON_BYTES)
end

function queue.read(core_entity: Handle): { QueueEntry }
    return if is_core(core_entity) then compact_entries(read_entries_raw(core_entity)) else {}
end

-- Sanitized console view projection of a core's request queue.
function queue.view_entries(core_entity: Handle): { QueueEntryView }
    local entries = queue.read(core_entity)
    local active_count = 0
    for _, entry in entries do
        if is_active_status(entry.status) then
            active_count += 1
        end
    end
    local out: { QueueEntryView } = {}
    local active_pos = 0
    for _, entry in entries do
        local active = is_active_status(entry.status)
        if active then
            active_pos += 1
        end
        local node_key = tree.node_label_key(entry.node)
            or ("lunatic/tfs:research.node." .. entry.node .. ".name")
        local missing_nodes = decode_missing(entry.missing)
        local missing_labels: { ui_label.PackLabel }? = nil
        if missing_nodes ~= nil then
            local labels: { ui_label.PackLabel } = {}
            for _, missing_id in missing_nodes do
                local mkey = tree.node_label_key(missing_id)
                    or ("lunatic/tfs:research.node." .. missing_id .. ".name")
                labels[#labels + 1] = ui_label.pack(mkey)
            end
            missing_labels = labels
        end
        out[#out + 1] = {
            id = entry.id,
            node = entry.node,
            node_label = ui_label.pack(node_key),
            dept = entry.dept,
            dept_hex = palette.department_hex(entry.dept),
            dept_label = DEPT_LABELS[entry.dept] or DEPT_LABELS.general,
            requester = entry.requester,
            status = entry.status,
            status_label = STATUS_LABELS[entry.status] or STATUS_LABELS.pending,
            approved = entry.approved,
            reason = entry.reason,
            reason_label = if entry.reason ~= nil then KNOWN_REASON_LABELS[entry.reason] else nil,
            missing = missing_nodes,
            missing_labels = missing_labels,
            active_index = if active then active_pos else nil,
            active_count = if active then active_count else nil,
        }
    end
    return out
end

-- File a new research request on `core_entity` under `dept` for `node_id`.
function queue.file_request(
    core_entity: Handle,
    actor: Handle,
    dept: string,
    node_id: string
): (boolean, string?, number?)
    if not is_core(core_entity) then
        return false, "not_attached", nil
    end
    if not sim.is_powered(core_entity) then
        return false, "unpowered", nil
    end
    if not actor.alive then
        return false, "unauthorized", nil
    end
    if not VALID_DEPTS[dept] then
        return false, "bad_request", nil
    end
    if not queue.can_request_dept(actor, dept) then
        return false, "dept_denied", nil
    end
    if type(node_id) ~= "string" or not tree.has_node(node_id) then
        return false, "unknown_node", nil
    end

    local entries = compact_entries(read_entries_raw(core_entity))
    local active_count = 0
    for _, entry in entries do
        if is_active_status(entry.status) then
            active_count += 1
            if entry.node == node_id then
                return false, "duplicate", nil
            end
        end
    end
    if active_count >= tuning.QUEUE_MAX_ACTIVE then
        return false, "queue_full", nil
    end

    local quote = sim.unlocks.quote(core_entity, tree.TREE_ID, node_id, tree.VIEWER_PERSPECTIVE)
    if quote.refusal == "already_unlocked" or quote.refusal == "max_rank_reached" then
        return false, "already_unlocked", nil
    end
    if quote.refusal == "excluded" or quote.refusal == "group_full" then
        return false, "excluded", nil
    end
    if quote.refusal == "unknown_node" or quote.refusal == "hidden" then
        return false, "unknown_node", nil
    end

    local status: QueueStatus = "pending"
    local reason: string? = nil
    local missing: string? = nil
    if quote.refusal == "missing_requirement" then
        status = "waiting"
        reason = tuning.QUEUE_KEYS.reason_missing_requirement
        missing = encode_missing(extract_missing_nodes(quote))
    end

    local req_id = next_request_id(core_entity, entries)
    local dept_key = dept :: tuning.DepartmentKey
    local created: QueueEntry = {
        id = req_id,
        node = node_id,
        dept = dept_key,
        requester = resolve_requester(actor, dept_key),
        status = status,
        approved = false,
        reason = reason,
        missing = missing,
    }
    table.insert(entries, active_count + 1, created)
    if save_entries(core_entity, entries) ~= nil then
        return false, "queue_full", nil
    end
    local body, mind = live_body_and_mind(actor)
    record_ledger(tuning.LEDGER_KINDS.filed, {
        core = core_entity,
        request_id = created.id,
        node = created.node,
        dept = created.dept,
        requester = created.requester,
        actor = body,
        mind = mind,
    })
    notify_change(core_entity)
    return true, nil, req_id
end

-- RD-only (non-silicon): move an active request one slot up or down.
function queue.reorder(
    core_entity: Handle,
    actor: Handle,
    request_id: number,
    direction: ReorderDirection
): (boolean, string?)
    local err = validate_rd_mutation(core_entity, actor, request_id)
    if err ~= nil then
        return false, err
    end
    if direction ~= "up" and direction ~= "down" then
        return false, "bad_request"
    end
    local entries = compact_entries(read_entries_raw(core_entity))
    local idx, active_count = find_active_entry(entries, request_id)
    if idx == nil then
        return false, "not_found"
    end
    local target_idx = if direction == "up" then idx - 1 else idx + 1
    if target_idx < 1 or target_idx > active_count then
        return false, "invalid_move"
    end
    local moved = entries[idx]
    entries[idx] = entries[target_idx]
    entries[target_idx] = moved
    if save_entries(core_entity, entries) ~= nil then
        return false, "queue_full"
    end
    local body, mind = live_body_and_mind(actor)
    record_ledger(tuning.LEDGER_KINDS.reordered, {
        core = core_entity,
        request_id = moved.id,
        node = moved.node,
        from_index = idx,
        to_index = target_idx,
        actor = body,
        mind = mind,
    })
    notify_change(core_entity)
    return true, nil
end

-- RD-only (non-silicon): approve an active request and move it to the front.
function queue.approve(
    core_entity: Handle,
    actor: Handle,
    request_id: number
): (boolean, string?)
    local err = validate_rd_mutation(core_entity, actor, request_id)
    if err ~= nil then
        return false, err
    end
    local entries = compact_entries(read_entries_raw(core_entity))
    local idx = find_active_entry(entries, request_id)
    if idx == nil then
        return false, "not_found"
    end
    local entry = entries[idx]
    if idx == 1 and entry.approved then
        return true, nil
    end
    table.remove(entries, idx)
    entry.approved = true
    table.insert(entries, 1, entry)
    if save_entries(core_entity, entries) ~= nil then
        return false, "queue_full"
    end
    local body, mind = live_body_and_mind(actor)
    record_ledger(tuning.LEDGER_KINDS.approved, {
        core = core_entity,
        request_id = entry.id,
        node = entry.node,
        actor = body,
        mind = mind,
    })
    notify_change(core_entity)
    return true, nil
end

-- RD-only (non-silicon): refuse an active request with a bounded sanitized reason.
function queue.refuse(
    core_entity: Handle,
    actor: Handle,
    request_id: number,
    raw_reason: string?
): (boolean, string?)
    local err = validate_rd_mutation(core_entity, actor, request_id)
    if err ~= nil then
        return false, err
    end
    local entries = compact_entries(read_entries_raw(core_entity))
    local idx = find_active_entry(entries, request_id)
    if idx == nil then
        return false, "not_found"
    end
    local entry = entries[idx]
    entry.status = "refused"
    entry.approved = false
    entry.reason = sanitize_text(raw_reason, tuning.MAX_REASON_BYTES) or tuning.QUEUE_KEYS.reason_refused
    entry.missing = nil
    if save_entries(core_entity, entries) ~= nil then
        return false, "queue_full"
    end
    local body, mind = live_body_and_mind(actor)
    record_ledger(tuning.LEDGER_KINDS.refused, {
        core = core_entity,
        request_id = entry.id,
        node = entry.node,
        reason = entry.reason or tuning.QUEUE_KEYS.reason_refused,
        actor = body,
        mind = mind,
    })
    notify_change(core_entity)
    return true, nil
end

-- Reconcile queued statuses (unlocked, excluded, prerequisites) without spending points.
function queue.reconcile_core(core_entity: Handle): ()
    run_pass(core_entity, false)
end

-- Work `core_entity`'s queue in order after a payment round, enforcing
-- head-of-line general-point hold while allowing department-funded entries.
function queue.process_core(core_entity: Handle): ()
    run_pass(core_entity, true)
end

return table.freeze(queue)
