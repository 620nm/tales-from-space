-- Research core, console, service, currency, and station unlock-tree tuning.
-- Tier costs copy tg `code/__DEFINES/research.dm:25-29`
-- (`TECHWEB_TIER_1_POINTS` through `TECHWEB_TIER_5_POINTS`).

local tuning = {}

export type DepartmentKey =
    "general"
    | "engineering"
    | "medical"
    | "security"
    | "supply"
    | "science"

export type NodePos = {
    read x: number,
    read y: number,
}

export type CostClauseSpec = {
    read amount: number,
    read accepts: { string },
}

export type RankCostSpec = {
    read clauses: { CostClauseSpec },
}

export type RequirementTargetSpec = {
    read node: string?,
    read group: string?,
}

export type RequirementSpec = {
    read kind: "all" | "any" | "at_least",
    read count: number?,
    read targets: { RequirementTargetSpec },
}

export type NodeSpec = {
    read id: string,
    read label_key: string,
    read description_key: string,
    read icon: string,
    read pos: NodePos,
    read max_rank: number,
    read group: string?,
    read costs: { RankCostSpec },
    read requirements: { RequirementSpec }?,
    read grants: { string },
}

export type AwardSpec = {
    read id: string,
    read dept: DepartmentKey,
    read amount: number,
    read per_target_cap: number?,
    read per_shift_cap: number,
    read threshold: number?,
}

export type RackReply = {
    read kind: string,
    read op: string,
    read ok: boolean,
    read reason: string?,
    read bay: number?,
    read ai_share: number?,
    read last_changer: string?,
}

-- Machine prototypes and device-network addressed service identifiers.
tuning.CORE_PROTOTYPE = "research_core"
tuning.CONSOLE_PROTOTYPE = "research_console"
tuning.SERVICE = "research.core"
tuning.REPLY_KIND = "research.status"
tuning.RACK_PROTOTYPE = "research_server_rack"
tuning.RACK_SERVICE = "research.rack"
tuning.RACK_REPLY_KIND = "research.rack.status"

-- Scripted console and core disk-drive window channels and action ceilings.
tuning.CONSOLE_CHANNEL = "research_console"
tuning.CONSOLE_PRESENTATION = "research/console"
tuning.CONSOLE_VIEW_KIND = "research_console"
tuning.CORE_CHANNEL = "research_core"

-- Portable station research backup file contract (`.rd`).
tuning.DISK_EXT = "rd"
tuning.DISK_HEADER = "RD1"
tuning.DISK_BACKUP_STEM = "research_backup"
tuning.DISK_MAX_FILE_BYTES = 8192
tuning.DISK_MAX_REPORTED_LINES = 32

local CONSOLE_ACTIONS: { [string]: number } = {
    refresh = 4,
    unlock = 64,
    disk_save = 4,
    disk_load = 4,
    request = 96,
    queue_reorder = 32,
    queue_approve = 16,
    queue_refuse = 160,
    view_mode = 16,
}
table.freeze(CONSOLE_ACTIONS)
tuning.CONSOLE_ACTIONS = CONSOLE_ACTIONS

local CORE_ACTIONS: { [string]: number } = {
    save = 0,
    load = 0,
    eject = 0,
}
table.freeze(CORE_ACTIONS)
tuning.CORE_ACTIONS = CORE_ACTIONS

-- Entity-field keys and caps for the core-stored research request queue.
tuning.QUEUE_FIELD = "lunatic/tfs:research_queue"
tuning.QUEUE_SEQ_FIELD = "lunatic/tfs:research_queue_seq"
tuning.QUEUE_MAX_ENTRIES = 256
tuning.QUEUE_MAX_ACTIVE = 64
tuning.QUEUE_MAX_SETTLED = 16
tuning.MAX_REQUESTER_BYTES = 64
tuning.MAX_REASON_BYTES = 128
tuning.MAX_MISSING_BYTES = 256

local LEDGER_KINDS = {
    filed = "lunatic/tfs:research_request_filed",
    approved = "lunatic/tfs:research_request_approved",
    reordered = "lunatic/tfs:research_request_reordered",
    refused = "lunatic/tfs:research_request_refused",
    closed = "lunatic/tfs:research_request_closed",
    fulfilled = "lunatic/tfs:research_request_fulfilled",
}
table.freeze(LEDGER_KINDS)
tuning.LEDGER_KINDS = LEDGER_KINDS

-- Station unlock tree identity and default viewer perspective.
tuning.TREE_ID = "lunatic/tfs:research.station"
tuning.TREE_VERSION = 1
tuning.VIEWER_PERSPECTIVE = "viewer"

-- AI Mind unlock tree, hidden test-only tree, and AI currency identity.
tuning.AI_TREE_ID = "lunatic/tfs:research.ai"
tuning.AI_HIDDEN_TREE_ID = "lunatic/tfs:research.ai_hidden"
tuning.AI_TREE_VERSION = 1
tuning.AI_CURRENCY_ID = "lunatic/tfs:research.pts.ai"
tuning.AI_CURRENCY_LABEL_KEY = "lunatic/tfs:research.currency.ai"
tuning.AI_TREE_NAME_KEY = "lunatic/tfs:research.ai.tree_name"
tuning.AI_OWNER_PERSPECTIVE = "owner"
tuning.AI_RD_INSPECTOR_PERSPECTIVE = "rd_inspector"
tuning.AI_HIDDEN_PERSPECTIVE = "secret_owner"
tuning.AI_TAMPER_REFUSED_KEY = "lunatic/tfs:research.rack.ai_tamper_refused"

-- Staff deposit and AI harness actions.
tuning.STAFF_DEPOSIT_ACTION = "lunatic/tfs:research_deposit"
tuning.STAFF_DEPOSIT_REQUIRES = "tfs_staff.restore"
tuning.STAFF_AI_DEPOSIT_ACTION = "lunatic/tfs:research_ai_deposit"
tuning.STAFF_AI_HIDDEN_UNLOCK_ACTION = "lunatic/tfs:research_ai_hidden_unlock"
tuning.STAFF_AI_RACK_SHARE_ACTION = "lunatic/tfs:research_ai_rack_share"

-- Station access words: RD unlocks directly; any listed department may view.
tuning.RD_ACCESS = "station.research_director"
tuning.COMMAND_ACCESS = "station.command"
local VIEW_ACCESS: { string } = {
    "station.science",
    "station.research_director",
    "station.engineering",
    "station.medical",
    "station.security",
    "station.supply",
}
table.freeze(VIEW_ACCESS)
tuning.VIEW_ACCESS = VIEW_ACCESS

local DEPT_ACCESS: { [string]: string } = {
    engineering = "station.engineering",
    medical = "station.medical",
    security = "station.security",
    supply = "station.supply",
    science = "station.science",
}
table.freeze(DEPT_ACCESS)
tuning.DEPT_ACCESS = DEPT_ACCESS

-- Service and request bounds.
tuning.MAX_NODE_ID_BYTES = 64
tuning.MAX_MAC_BYTES = 32
tuning.PENDING_SECONDS = 5
tuning.MAX_BALANCE = 1000000

-- tg `code/__DEFINES/research.dm:25-29` tier point costs.
tuning.TIER_1_COST = 40
tuning.TIER_2_COST = 80
tuning.TIER_3_COST = 120
tuning.TIER_4_COST = 160
tuning.TIER_5_COST = 200

local CURRENCY_ORDER: { DepartmentKey } = {
    "general",
    "engineering",
    "medical",
    "security",
    "supply",
    "science",
}
table.freeze(CURRENCY_ORDER)

local CURRENCY_IDS: { [string]: string } = {
    general = "lunatic/tfs:research.pts.general",
    engineering = "lunatic/tfs:research.pts.engineering",
    medical = "lunatic/tfs:research.pts.medical",
    security = "lunatic/tfs:research.pts.security",
    supply = "lunatic/tfs:research.pts.supply",
    science = "lunatic/tfs:research.pts.science",
}
table.freeze(CURRENCY_IDS)

local CURRENCY_LIST: { string } = {
    CURRENCY_IDS.general,
    CURRENCY_IDS.engineering,
    CURRENCY_IDS.medical,
    CURRENCY_IDS.security,
    CURRENCY_IDS.supply,
    CURRENCY_IDS.science,
}
table.freeze(CURRENCY_LIST)

local CURRENCY_LABEL_KEYS: { [string]: string } = {
    general = "lunatic/tfs:research.currency.general",
    engineering = "lunatic/tfs:research.currency.engineering",
    medical = "lunatic/tfs:research.currency.medical",
    security = "lunatic/tfs:research.currency.security",
    supply = "lunatic/tfs:research.currency.supply",
    science = "lunatic/tfs:research.currency.science",
}
table.freeze(CURRENCY_LABEL_KEYS)

tuning.CURRENCY_ORDER = CURRENCY_ORDER
tuning.CURRENCY_IDS = CURRENCY_IDS
tuning.CURRENCY_LIST = CURRENCY_LIST
tuning.CURRENCY_LABEL_KEYS = CURRENCY_LABEL_KEYS

-- Choice group: pick 1 of 2 server compute architectures.
tuning.CHOICE_GROUP_ID = "compute_architecture"
tuning.CHOICE_GROUP_MIN = 1
tuning.CHOICE_GROUP_MAX = 1
local CHOICE_GROUP_MEMBERS: { string } = {
    "branch_efficiency",
    "branch_throughput",
}
table.freeze(CHOICE_GROUP_MEMBERS)
tuning.CHOICE_GROUP_MEMBERS = CHOICE_GROUP_MEMBERS

local PTS_GEN = CURRENCY_IDS.general
local PTS_ENG = CURRENCY_IDS.engineering
local PTS_MED = CURRENCY_IDS.medical
local PTS_SEC = CURRENCY_IDS.security
local PTS_SUP = CURRENCY_IDS.supply
local PTS_SCI = CURRENCY_IDS.science

local function cost_clause(amount: number, accepts: { string }): CostClauseSpec
    table.freeze(accepts)
    local clause: CostClauseSpec = {
        amount = amount,
        accepts = accepts,
    }
    return table.freeze(clause)
end

local function rank_cost(clauses: { CostClauseSpec }): { RankCostSpec }
    table.freeze(clauses)
    local rank: RankCostSpec = { clauses = clauses }
    table.freeze(rank)
    local ranks: { RankCostSpec } = { rank }
    return table.freeze(ranks)
end

local function single_cost(amount: number, accepts: { string }): { RankCostSpec }
    return rank_cost({ cost_clause(amount, accepts) })
end

local function require_node(node_id: string): { RequirementSpec }
    local target: RequirementTargetSpec = { node = node_id }
    table.freeze(target)
    local targets: { RequirementTargetSpec } = { target }
    table.freeze(targets)
    local req: RequirementSpec = {
        kind = "all",
        targets = targets,
    }
    table.freeze(req)
    local list: { RequirementSpec } = { req }
    return table.freeze(list)
end

local function node_spec(spec: NodeSpec): NodeSpec
    table.freeze(spec.pos)
    table.freeze(spec.grants)
    return table.freeze(spec)
end

-- First station tree: integer grid coordinates cleanly laid out for `UnlockTree`
-- (non-negative, zero overlaps, zero crossing edges), unlocking only things
-- that exist: stock-part tiers 2-4, server upgrades, and one pick-1-of-2 choice.
local NODES: { NodeSpec } = {
    node_spec({
        id = "root",
        label_key = "lunatic/tfs:research.node.root.name",
        description_key = "lunatic/tfs:research.node.root.desc",
        icon = "research_core",
        pos = { x = 0, y = 1 },
        max_rank = 1,
        costs = single_cost(tuning.TIER_1_COST, { PTS_SCI, PTS_GEN }),
        grants = { "research_baseline" },
    }),
    node_spec({
        id = "stock_parts_t2",
        label_key = "lunatic/tfs:research.node.stock_parts_t2.name",
        description_key = "lunatic/tfs:research.node.stock_parts_t2.desc",
        icon = "adv_capacitor",
        pos = { x = 1, y = 0 },
        max_rank = 1,
        costs = single_cost(tuning.TIER_2_COST, { PTS_ENG, PTS_GEN }),
        requirements = require_node("root"),
        grants = { "stock_tier2" },
    }),
    node_spec({
        id = "stock_parts_t3",
        label_key = "lunatic/tfs:research.node.stock_parts_t3.name",
        description_key = "lunatic/tfs:research.node.stock_parts_t3.desc",
        icon = "super_matter_bin",
        pos = { x = 2, y = 0 },
        max_rank = 1,
        costs = rank_cost({
            cost_clause(tuning.TIER_2_COST, { PTS_ENG, PTS_GEN }),
            cost_clause(tuning.TIER_1_COST, { PTS_SUP, PTS_GEN }),
        }),
        requirements = require_node("stock_parts_t2"),
        grants = { "stock_tier3" },
    }),
    node_spec({
        id = "stock_parts_t4",
        label_key = "lunatic/tfs:research.node.stock_parts_t4.name",
        description_key = "lunatic/tfs:research.node.stock_parts_t4.desc",
        icon = "quadratic_capacitor",
        pos = { x = 3, y = 0 },
        max_rank = 1,
        costs = rank_cost({
            cost_clause(tuning.TIER_3_COST, { PTS_SCI, PTS_GEN }),
            cost_clause(tuning.TIER_2_COST, { PTS_ENG, PTS_GEN }),
        }),
        requirements = require_node("stock_parts_t3"),
        grants = { "stock_tier4" },
    }),
    node_spec({
        id = "server_overclock",
        label_key = "lunatic/tfs:research.node.server_overclock.name",
        description_key = "lunatic/tfs:research.node.server_overclock.desc",
        icon = "research_server",
        pos = { x = 1, y = 1 },
        max_rank = 1,
        costs = single_cost(tuning.TIER_2_COST, { PTS_SEC, PTS_GEN }),
        requirements = require_node("root"),
        grants = { "server_overclock" },
    }),
    node_spec({
        id = "server_cooling",
        label_key = "lunatic/tfs:research.node.server_cooling.name",
        description_key = "lunatic/tfs:research.node.server_cooling.desc",
        icon = "research_server",
        pos = { x = 1, y = 2 },
        max_rank = 1,
        costs = single_cost(tuning.TIER_2_COST, { PTS_MED, PTS_GEN }),
        requirements = require_node("root"),
        grants = { "server_cooling" },
    }),
    node_spec({
        id = "branch_throughput",
        label_key = "lunatic/tfs:research.node.branch_throughput.name",
        description_key = "lunatic/tfs:research.node.branch_throughput.desc",
        icon = "research_server_rack",
        pos = { x = 2, y = 1 },
        max_rank = 1,
        group = tuning.CHOICE_GROUP_ID,
        costs = single_cost(tuning.TIER_4_COST, { PTS_SCI, PTS_GEN }),
        requirements = require_node("server_overclock"),
        grants = { "server_throughput" },
    }),
    node_spec({
        id = "branch_efficiency",
        label_key = "lunatic/tfs:research.node.branch_efficiency.name",
        description_key = "lunatic/tfs:research.node.branch_efficiency.desc",
        icon = "research_server_rack",
        pos = { x = 2, y = 2 },
        max_rank = 1,
        group = tuning.CHOICE_GROUP_ID,
        costs = single_cost(tuning.TIER_4_COST, { PTS_SUP, PTS_GEN }),
        requirements = require_node("server_cooling"),
        grants = { "server_efficiency" },
    }),
}
table.freeze(NODES)
tuning.NODES = NODES

-- Structural AI Mind unlock tree (Ruling A3: scaffolding only, zero runtime perks).
local AI_NODES: { NodeSpec } = {
    node_spec({
        id = "ai_core_link",
        label_key = "lunatic/tfs:research.ai.node.ai_core_link.name",
        description_key = "lunatic/tfs:research.ai.node.ai_core_link.desc",
        icon = "station_ai_core",
        pos = { x = 0, y = 1 },
        max_rank = 1,
        costs = single_cost(10, { tuning.AI_CURRENCY_ID }),
        grants = { "ai_core_link" },
    }),
    node_spec({
        id = "ai_diag_bus",
        label_key = "lunatic/tfs:research.ai.node.ai_diag_bus.name",
        description_key = "lunatic/tfs:research.ai.node.ai_diag_bus.desc",
        icon = "network_card",
        pos = { x = 1, y = 0 },
        max_rank = 1,
        costs = single_cost(15, { tuning.AI_CURRENCY_ID }),
        requirements = require_node("ai_core_link"),
        grants = { "ai_diag_bus" },
    }),
    node_spec({
        id = "ai_telemetry_bus",
        label_key = "lunatic/tfs:research.ai.node.ai_telemetry_bus.name",
        description_key = "lunatic/tfs:research.ai.node.ai_telemetry_bus.desc",
        icon = "research_server",
        pos = { x = 1, y = 2 },
        max_rank = 1,
        costs = single_cost(15, { tuning.AI_CURRENCY_ID }),
        requirements = require_node("ai_core_link"),
        grants = { "ai_telemetry_bus" },
    }),
}
table.freeze(AI_NODES)
tuning.AI_NODES = AI_NODES

-- Authority-only hidden AI tree for RD inspector non-interference verification.
local AI_HIDDEN_NODES: { NodeSpec } = {
    node_spec({
        id = "hidden_probe",
        label_key = "lunatic/tfs:research.ai_hidden.node.hidden_probe.name",
        description_key = "lunatic/tfs:research.ai_hidden.node.hidden_probe.desc",
        icon = "network_card",
        pos = { x = 0, y = 0 },
        max_rank = 1,
        costs = single_cost(5, { tuning.AI_CURRENCY_ID }),
        grants = { "ai_hidden_probe" },
    }),
}
table.freeze(AI_HIDDEN_NODES)
tuning.AI_HIDDEN_NODES = AI_HIDDEN_NODES

-- Console and refusal locale keys shared by `core.luau` and `console.luau`.
local CONSOLE_KEYS = {
    title = "lunatic/tfs:research.console.title",
    refresh = "lunatic/tfs:research.console.refresh",
    unlock = "lunatic/tfs:research.console.unlock",
    read_only = "lunatic/tfs:research.console.read_only",
    status_online = "lunatic/tfs:research.console.status_online",
    status_offline = "lunatic/tfs:research.console.status_offline",
    status_unpowered = "lunatic/tfs:research.console.status_unpowered",
    balances = "lunatic/tfs:research.console.balances",
    core_label = "lunatic/tfs:research.console.core_label",
}
table.freeze(CONSOLE_KEYS)
tuning.CONSOLE_KEYS = CONSOLE_KEYS

local DISK_KEYS = {
    panel_title = "lunatic/tfs:research.disk.panel_title",
    status_powered = "lunatic/tfs:research.disk.status_powered",
    status_unpowered = "lunatic/tfs:research.disk.status_unpowered",
    drive_empty = "lunatic/tfs:research.disk.drive_empty",
    drive_loaded = "lunatic/tfs:research.disk.drive_loaded",
    drive_backup = "lunatic/tfs:research.disk.drive_backup",
    rd_required = "lunatic/tfs:research.disk.rd_required",
    action_save = "lunatic/tfs:research.disk.action_save",
    action_load = "lunatic/tfs:research.disk.action_load",
    action_eject = "lunatic/tfs:research.disk.action_eject",
    unpowered = "lunatic/tfs:research.disk.unpowered",
    rd_only = "lunatic/tfs:research.disk.rd_only",
    no_disk = "lunatic/tfs:research.disk.no_disk",
    not_writable = "lunatic/tfs:research.disk.not_writable",
    too_large = "lunatic/tfs:research.disk.too_large",
    write_failed = "lunatic/tfs:research.disk.write_failed",
    saved = "lunatic/tfs:research.disk.saved",
    saved_empty = "lunatic/tfs:research.disk.saved_empty",
    no_rd_file = "lunatic/tfs:research.disk.no_rd_file",
    bad_format = "lunatic/tfs:research.disk.bad_format",
    unrecognized_line = "lunatic/tfs:research.disk.unrecognized_line",
    refused_node = "lunatic/tfs:research.disk.refused_node",
    loaded = "lunatic/tfs:research.disk.loaded",
    loaded_none = "lunatic/tfs:research.disk.loaded_none",
    import_failed = "lunatic/tfs:research.disk.import_failed",
}
table.freeze(DISK_KEYS)
tuning.DISK_KEYS = DISK_KEYS

local QUEUE_KEYS = {
    title = "lunatic/tfs:research.queue.title",
    empty = "lunatic/tfs:research.queue.empty",
    auto_mode = "lunatic/tfs:research.queue.auto_mode",
    rd_mode = "lunatic/tfs:research.queue.rd_mode",
    status_pending = "lunatic/tfs:research.queue.status.pending",
    status_waiting = "lunatic/tfs:research.queue.status.waiting",
    status_refused = "lunatic/tfs:research.queue.status.refused",
    status_closed = "lunatic/tfs:research.queue.status.closed",
    status_unlocked = "lunatic/tfs:research.queue.status.unlocked",
    reason_excluded = "lunatic/tfs:research.queue.reason.excluded",
    reason_missing_requirement = "lunatic/tfs:research.queue.reason.missing_requirement",
    reason_insufficient_funds = "lunatic/tfs:research.queue.reason.insufficient_funds",
    reason_holding_general = "lunatic/tfs:research.queue.reason.holding_general",
    reason_refused = "lunatic/tfs:research.queue.reason.refused",
}
table.freeze(QUEUE_KEYS)
tuning.QUEUE_KEYS = QUEUE_KEYS

local REFUSAL_KEYS: { [string]: string } = {
    access_denied = "lunatic/tfs:research.refusal.access_denied",
    already_unlocked = "lunatic/tfs:research.refusal.already_unlocked",
    max_rank_reached = "lunatic/tfs:research.refusal.already_unlocked",
    bad_request = "lunatic/tfs:research.queue.refusal.bad_request",
    core_lost = "lunatic/tfs:research.refusal.core_lost",
    dept_denied = "lunatic/tfs:research.queue.refusal.dept_denied",
    duplicate = "lunatic/tfs:research.queue.refusal.duplicate",
    excluded = "lunatic/tfs:research.refusal.excluded",
    group_full = "lunatic/tfs:research.refusal.group_full",
    insufficient_funds = "lunatic/tfs:research.refusal.insufficient_funds",
    invalid_move = "lunatic/tfs:research.queue.refusal.invalid_move",
    missing_requirement = "lunatic/tfs:research.refusal.missing_requirement",
    no_core = "lunatic/tfs:research.refusal.no_core",
    not_attached = "lunatic/tfs:research.refusal.no_core",
    not_found = "lunatic/tfs:research.queue.refusal.not_found",
    no_network = "lunatic/tfs:research.refusal.no_network",
    no_power = "lunatic/tfs:research.refusal.no_power",
    queue_full = "lunatic/tfs:research.queue.refusal.full",
    unpowered = "lunatic/tfs:research.refusal.no_power",
    unauthorized = "lunatic/tfs:research.refusal.rd_only",
    rd_only = "lunatic/tfs:research.refusal.rd_only",
    rd_queue_only = "lunatic/tfs:research.queue.refusal.rd_only",
    unknown_node = "lunatic/tfs:research.refusal.unknown_node",
    unreachable = "lunatic/tfs:research.refusal.unreachable",
    no_disk = DISK_KEYS.no_disk,
    no_rd_file = DISK_KEYS.no_rd_file,
    bad_format = DISK_KEYS.bad_format,
    not_writable = DISK_KEYS.not_writable,
    no_store = DISK_KEYS.not_writable,
    too_large = DISK_KEYS.too_large,
    write_failed = DISK_KEYS.write_failed,
    import_failed = DISK_KEYS.import_failed,
}
table.freeze(REFUSAL_KEYS)
tuning.REFUSAL_KEYS = REFUSAL_KEYS

tuning.AWARDS_NO_CORE_KEY = "lunatic/tfs:research.awards.no_core"

local MESSAGE_KEYS: { string } = {
    "lunatic/tfs:research.awards.no_core",
    "lunatic/tfs:research.refusal.access_denied",
    "lunatic/tfs:research.refusal.already_unlocked",
    "lunatic/tfs:research.refusal.core_lost",
    "lunatic/tfs:research.refusal.excluded",
    "lunatic/tfs:research.refusal.group_full",
    "lunatic/tfs:research.refusal.insufficient_funds",
    "lunatic/tfs:research.refusal.missing_requirement",
    "lunatic/tfs:research.refusal.no_core",
    "lunatic/tfs:research.refusal.no_network",
    "lunatic/tfs:research.refusal.no_power",
    "lunatic/tfs:research.refusal.rd_only",
    "lunatic/tfs:research.refusal.unknown_node",
    "lunatic/tfs:research.refusal.unreachable",
    "lunatic/tfs:research.queue.refusal.bad_request",
    "lunatic/tfs:research.queue.refusal.dept_denied",
    "lunatic/tfs:research.queue.refusal.duplicate",
    "lunatic/tfs:research.queue.refusal.full",
    "lunatic/tfs:research.queue.refusal.invalid_move",
    "lunatic/tfs:research.queue.refusal.not_found",
    "lunatic/tfs:research.queue.refusal.rd_only",
}
table.freeze(MESSAGE_KEYS)
tuning.MESSAGE_KEYS = MESSAGE_KEYS

local function award_spec(spec: AwardSpec): AwardSpec
    return table.freeze(spec)
end

-- Exact 10 departmental point sources (2 per department: engineering, medical,
-- security, supply, science). Caps are point ceilings per distinct target and
-- per shift; thresholds convert continuous/batched work (liters, joules, mol)
-- into discrete point deposits.
local AWARD_ORDER: { string } = {
    "eng_light_refit",
    "eng_phase_flush",
    "med_surgery_step",
    "med_defib",
    "sec_camera_restore",
    "sec_blood_forensics",
    "sup_tanker_unload",
    "sup_ripley_crate_load",
    "sci_reflection_heat",
    "sci_electrolyzer_split",
}
table.freeze(AWARD_ORDER)
tuning.AWARD_ORDER = AWARD_ORDER

local AWARDS: { [string]: AwardSpec } = {
    eng_light_refit = award_spec({
        id = "eng_light_refit",
        dept = "engineering",
        amount = 10,
        per_target_cap = 10,
        per_shift_cap = 120,
    }),
    eng_phase_flush = award_spec({
        id = "eng_phase_flush",
        dept = "engineering",
        amount = 15,
        per_target_cap = 15,
        per_shift_cap = 150,
    }),
    med_surgery_step = award_spec({
        id = "med_surgery_step",
        dept = "medical",
        amount = 10,
        per_target_cap = 10,
        per_shift_cap = 160,
    }),
    med_defib = award_spec({
        id = "med_defib",
        dept = "medical",
        amount = 20,
        per_target_cap = 20,
        per_shift_cap = 120,
    }),
    sec_camera_restore = award_spec({
        id = "sec_camera_restore",
        dept = "security",
        amount = 15,
        per_target_cap = 15,
        per_shift_cap = 120,
    }),
    sec_blood_forensics = award_spec({
        id = "sec_blood_forensics",
        dept = "security",
        amount = 15,
        per_target_cap = 15,
        per_shift_cap = 120,
    }),
    sup_tanker_unload = award_spec({
        id = "sup_tanker_unload",
        dept = "supply",
        amount = 15,
        per_target_cap = 240,
        per_shift_cap = 240,
        threshold = 250,
    }),
    sup_ripley_crate_load = award_spec({
        id = "sup_ripley_crate_load",
        dept = "supply",
        amount = 10,
        per_target_cap = 10,
        per_shift_cap = 120,
    }),
    sci_reflection_heat = award_spec({
        id = "sci_reflection_heat",
        dept = "science",
        amount = 10,
        per_target_cap = 160,
        per_shift_cap = 200,
        threshold = 200000,
    }),
    sci_electrolyzer_split = award_spec({
        id = "sci_electrolyzer_split",
        dept = "science",
        amount = 10,
        per_target_cap = 100,
        per_shift_cap = 160,
        threshold = 0.25,
    }),
}
table.freeze(AWARDS)
tuning.AWARDS = AWARDS

local RACK_BAY_COUNT = 10
local RACK_OPS: { [string]: boolean } = { status = true, set_ai_share = true }
table.freeze(RACK_OPS)
local RACK_REQUEST_KEYS: { [string]: boolean } = { op = true, bay = true, pct = true }
table.freeze(RACK_REQUEST_KEYS)
local RACK_REASONS: { [string]: boolean } = {
    unpowered = true,
    unreachable = true,
    unauthorized = true,
    bad_request = true,
    empty_bay = true,
}
table.freeze(RACK_REASONS)
tuning.RACK_OPS = RACK_OPS

-- Validate an addressed `research.rack` request payload; rejects extra keys or out-of-range values.
function tuning.valid_rack_request(payload: unknown): boolean
    if type(payload) ~= "table" then
        return false
    end
    local fields = payload :: { [unknown]: unknown }
    for key in fields do
        if type(key) ~= "string" or not RACK_REQUEST_KEYS[key] then
            return false
        end
    end
    local op = fields.op
    if type(op) ~= "string" or not RACK_OPS[op] then
        return false
    end
    if op == "status" then
        return fields.bay == nil and fields.pct == nil
    end
    local bay, pct = fields.bay, fields.pct
    if type(bay) ~= "number" or bay ~= bay or bay % 1 ~= 0 or bay < 1 or bay > RACK_BAY_COUNT then
        return false
    end
    return type(pct) == "number" and pct == pct and pct >= 0 and pct <= 100
end

-- Sanitize a `research.rack.status` service reply into plain data, or nil.
function tuning.sanitize_rack_reply(payload: unknown): RackReply?
    if type(payload) ~= "table" then
        return nil
    end
    local fields = payload :: { [string]: unknown }
    local op = fields.op
    if
        fields.kind ~= tuning.RACK_REPLY_KIND
        or type(op) ~= "string"
        or not RACK_OPS[op]
        or type(fields.ok) ~= "boolean"
    then
        return nil
    end
    local reason = fields.reason
    if reason ~= nil and (type(reason) ~= "string" or not RACK_REASONS[reason]) then
        return nil
    end
    local bay = if type(fields.bay) == "number"
            and fields.bay >= 1
            and fields.bay <= RACK_BAY_COUNT
            and fields.bay % 1 == 0
        then fields.bay
        else nil
    local share = if type(fields.ai_share) == "number"
            and fields.ai_share >= 0
            and fields.ai_share <= 100
        then fields.ai_share
        else nil
    local changer = if type(fields.last_changer) == "string"
            and #(fields.last_changer :: string) <= 64
        then fields.last_changer :: string
        else nil
    return {
        kind = tuning.RACK_REPLY_KIND,
        op = op,
        ok = fields.ok,
        reason = reason :: string?,
        bay = bay,
        ai_share = share,
        last_changer = changer,
    }
end

return table.freeze(tuning)
