-- Station research request queue:
-- 1. Pure checks for silicon plan gating, refusal reason sanitization, and
--    strict closed request validation on `research.core`.
-- 2. No active RD: Captain (`id_captain`) files a `supply` request waiting on
--    missing prereq (`root`), duplicate requests are refused, FCFS runs
--    automatically on payment rounds, a costly `general` head holds `general`
--    points without blocking a `medical` request paid purely with `medical`
--    points, and a pick-1-of-2 choice auto-closes its excluded sibling.
-- 3. Active RD + silicon refusal: RD reorders, approves (moves to front), and
--    refuses with a reason (ledger row + UI readout), while non-RD crew and
--    silicon units (`station_ai` and piloted `android_shell`) are refused.
local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")

local CHANNEL = "research_console"
local PTS_GENERAL = "lunatic/tfs:research.pts.general"
local PTS_MEDICAL = "lunatic/tfs:research.pts.medical"

type NodeMirror = {
    display_index: number,
    id: string,
    status: string,
    rank: number,
    max_rank: number,
    affordable: boolean?,
}

type FeedMirror = {
    active: boolean,
    currency_by_index: { [number]: string },
    balances: { [string]: number },
    node_by_index: { [number]: NodeMirror },
    nodes: { [string]: NodeMirror },
}

local function new_mirror(): FeedMirror
    return {
        active = false,
        currency_by_index = {},
        balances = {},
        node_by_index = {},
        nodes = {},
    }
end

local function drain_unlock_frames(player: number, mirror: FeedMirror): number
    local count = 0
    for _, raw in t.received(player, "UnlockTreeSnapshot") do
        local frame = ui_controls.record(raw)
        if frame.kind == "UnlockTreeSnapshot" then
            count += 1
            local op = ui_controls.text(frame.op)
            if op == "replace" then
                mirror.active = true
                table.clear(mirror.currency_by_index)
                table.clear(mirror.balances)
                table.clear(mirror.node_by_index)
                table.clear(mirror.nodes)
                local snap = ui_controls.record(frame.value)
                for _, cur in ui_controls.rows(snap.currencies) do
                    local idx = ui_controls.number(cur.index)
                    local cid = ui_controls.text(cur.id)
                    mirror.currency_by_index[idx] = cid
                    mirror.balances[cid] = ui_controls.number(cur.balance)
                end
                for _, node in ui_controls.rows(snap.nodes) do
                    local idx = ui_controls.number(node.display_index)
                    local nid = ui_controls.text(node.id)
                    local entry: NodeMirror = {
                        display_index = idx,
                        id = nid,
                        status = ui_controls.text(node.status),
                        rank = ui_controls.number(node.rank),
                        max_rank = ui_controls.number(node.max_rank),
                        affordable = if type(node.affordable) == "boolean"
                            then node.affordable :: boolean
                            else nil,
                    }
                    mirror.node_by_index[idx] = entry
                    mirror.nodes[nid] = entry
                end
            elseif op == "set" then
                local payload = ui_controls.record(frame.value)
                local delta = if payload.value ~= nil then ui_controls.record(payload.value) else payload
                if delta.currencies ~= nil then
                    for _, cur in ui_controls.rows(delta.currencies) do
                        local cid = mirror.currency_by_index[ui_controls.number(cur.index)]
                        if cid ~= nil then
                            mirror.balances[cid] = ui_controls.number(cur.balance)
                        end
                    end
                end
                if delta.nodes ~= nil then
                    for _, node in ui_controls.rows(delta.nodes) do
                        local entry = mirror.node_by_index[ui_controls.number(node.display_index)]
                        if entry ~= nil then
                            entry.status = ui_controls.text(node.status)
                            entry.rank = ui_controls.number(node.rank)
                            entry.affordable = if type(node.affordable) == "boolean"
                                then node.affordable :: boolean
                                else nil
                        end
                    end
                end
            elseif op == "clear" then
                mirror.active = false
            end
        end
    end
    return count
end

local function console_data(player: number, tag: string?): ui_controls.Record
    local panel = ui_controls.record(
        assert(t.ui(player, CHANNEL), "research console open: " .. (tag or "?"))
    )
    assert(panel.document == "script", "research console is a script document")
    return ui_controls.record(panel.data)
end

local function console_prefix(player: number): string
    local scope = assert(t.ui_document(player, CHANNEL), "research console document scope")
    return "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
end

local function open_console(player: number, x: number, y: number): ()
    assert(t.hands(player).held == nil, "empty hand opens research console")
    t.click(player, x, y, assert(t.target_at(player, x, y, "research_console")))
    t.run_ticks(3)
end

local function core_entity_id(player: number, x: number, y: number): number
    local target = assert(t.target_at(player, x, y, "research_core"), "research core visible")
    for _, row in t.ledger_rows("unlock_attached") do
        local rec = ui_controls.record(row)
        local carrier = ui_controls.record(rec.target)
        if carrier.carrier == "entity" and type(carrier.entity) == "number" then
            local entity_id = carrier.entity :: number
            if t.same_target(entity_id, target) then
                return entity_id
            end
        end
    end
    error("no unlock_attached ledger row matched research_core")
end

local function deposit_points(
    operator: number,
    core_id: number,
    amounts: { [string]: SpecJsonValue }
): ()
    local answer = t.staff_action(operator, "lunatic/tfs:research_deposit", {
        target = core_id,
        args = amounts,
    })
    assert(answer.ok, "staff research deposit succeeded")
    t.run_ticks(3)
end

local function queue_rows(player: number): { ui_controls.Record }
    local data = console_data(player, "queue_rows")
    return ui_controls.rows(data.queue or {})
end

local function find_queue_row(player: number, node_id: string): ui_controls.Record?
    for _, row in queue_rows(player) do
        if row.node == node_id then
            return row
        end
    end
    return nil
end

local function active_node_order(player: number): { string }
    local out: { string } = {}
    for _, row in queue_rows(player) do
        if row.status == "pending" or row.status == "waiting" then
            out[#out + 1] = ui_controls.text(row.node)
        end
    end
    return out
end

local function press_unlock(player: number, mirror: FeedMirror, node_id: string): ()
    local prefix = console_prefix(player)
    local node = assert(mirror.nodes[node_id], "known unlock node: " .. node_id)
    t.ui_press(player, prefix .. "/tree/node/" .. tostring(node.display_index))
    t.run_ticks(1)
    t.ui_press(player, prefix .. "/tree/unlock")
    t.run_seconds(0.6)
end

local function press_request(player: number, mirror: FeedMirror, dept: string, node_id: string): ()
    local prefix = console_prefix(player)
    local node = assert(mirror.nodes[node_id], "known unlock node: " .. node_id)
    t.ui_press(player, prefix .. "/tree/node/" .. tostring(node.display_index))
    t.run_ticks(1)
    local dept_id = prefix .. "/queue/dept"
    t.ui_edit(player, dept_id, dept)
    t.ui_press(player, dept_id, "change")
    t.run_ticks(1)
    t.ui_press(player, prefix .. "/queue/request")
    t.run_seconds(0.6)
end

local function press_reorder(player: number, request_id: number, direction: "up" | "down"): ()
    local prefix = console_prefix(player)
    t.ui_press(player, prefix .. "/queue/item/" .. tostring(request_id) .. "/" .. direction)
    t.run_seconds(0.6)
end

local function press_approve(player: number, request_id: number): ()
    local prefix = console_prefix(player)
    t.ui_press(player, prefix .. "/queue/item/" .. tostring(request_id) .. "/approve")
    t.run_seconds(0.6)
end

local function press_refuse(player: number, request_id: number, reason: string): ()
    local prefix = console_prefix(player)
    local base = prefix .. "/queue/item/" .. tostring(request_id) .. "/refuse"
    t.ui_edit(player, base .. "/reason", reason)
    t.ui_press(player, base)
    t.run_seconds(0.6)
end

local function ledger_fields(kind: string, index: number): ui_controls.Record
    local rows = t.ledger_rows(kind)
    local row = ui_controls.record(assert(rows[index], "missing ledger row: " .. kind))
    return ui_controls.record(row.fields)
end

-- ---------------------------------------------------------------
-- 1. Pure queue & core request validation unit checks
-- ---------------------------------------------------------------
local queue_mod = ui_controls.record(t.content_module("research/queue"))
local core_mod = ui_controls.record(t.content_module("research/core"))

local is_silicon_plan = queue_mod.is_silicon_plan :: (unknown) -> boolean
local is_silicon = queue_mod.is_silicon :: (unknown) -> boolean
local can_request_dept = queue_mod.can_request_dept :: (unknown, string) -> boolean
assert(is_silicon_plan("station_ai") == true, "station_ai is classified as silicon")
assert(is_silicon_plan("android") == true, "android is classified as silicon")
assert(is_silicon_plan("android_shell") == true, "android_shell is classified as silicon")
assert(is_silicon_plan("human") == false, "human is not silicon")
assert(is_silicon(nil) == false, "is_silicon handles nil safely")
assert(can_request_dept(nil, "science") == false, "can_request_dept rejects nil actor")

local sanitize_reason = queue_mod.sanitize_reason :: (unknown) -> string?
assert(sanitize_reason("  Save   points\nfor\tTier 3  ") == "Save points for Tier 3", "reason trims and collapses controls")
assert(sanitize_reason("   \t\r\n  ") == nil, "blank reason sanitizes to nil")
local long_reason = sanitize_reason(string.rep("x", 200))
assert(long_reason ~= nil and #long_reason == 128, "reason caps cleanly at 128 bytes")

local valid_request = core_mod.valid_request :: (unknown) -> boolean
assert(valid_request({ op = "request", dept = "supply", node = "stock_parts_t2" }), "valid request op accepted")
assert(valid_request({ op = "queue_reorder", request_id = 1, direction = "up" }), "valid reorder op accepted")
assert(valid_request({ op = "queue_approve", request_id = 2 }), "valid approve op accepted")
assert(valid_request({ op = "queue_refuse", request_id = 2, reason = "Later" }), "valid refuse op accepted")
assert(not valid_request({ op = "request", dept = "supply", node = "root", extra = true }), "extra keys rejected")
assert(not valid_request({ op = "queue_approve", request_id = 1, node = "root" }), "cross-op extra key rejected")
assert(not valid_request({ op = "queue_reorder", request_id = 1, direction = "sideways" }), "bad direction rejected")

-- ---------------------------------------------------------------
-- 2. No active RD: Captain supply request, waiting prereq naming `root`,
--    duplicate refusal, FCFS automatic execution, general head hold NOT
--    blocking a medical-funded request, and pick-1-of-2 choice auto-close.
-- ---------------------------------------------------------------
local NO_RD_WORLD = [==[(
    name: "research queue no-rd bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "########",
                "#G.....#",
                "#..o...#",
                "#......#",
                "#......#",
                "########",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "apn"),
                (4, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (2, 3, "player_spawn", { "jobs": "scientist" }),
                (4, 3, "player_spawn", { "jobs": "medic" }),
                (3, 4, "player_spawn", { "jobs": "captain" }),
                (2, 4, "player_spawn", { "jobs": "assistant" }),
            ],
            machines: [
                (5, 2, "research_core"),
                (3, 3, "research_console"),
            ],
            links: [(4, 1, 5, 2), (4, 1, 3, 3)],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
        "........",
        "........",
    ],
)]==]

t.world(NO_RD_WORLD, 0, "space_station")
local sci = t.join("scientist")
local medic = t.join("medic")
local captain = t.join("captain")
local assistant = t.join("assistant")
local _ = t.received(sci)
local _ = t.received(medic)
local _ = t.received(captain)
t.run_seconds(1.0)

local core_id = core_entity_id(captain, 5, 2)

-- Assistant lacks department access and cannot open console or file requests.
open_console(assistant, 3, 3)
assert(t.ui(assistant, CHANNEL) == nil, "assistant cannot open research console")

local sci_mirror = new_mirror()
local medic_mirror = new_mirror()
local cap_mirror = new_mirror()
open_console(sci, 3, 3)
open_console(medic, 3, 3)
open_console(captain, 3, 3)
assert(drain_unlock_frames(sci, sci_mirror) >= 1, "scientist receives unlock feed")
assert(drain_unlock_frames(medic, medic_mirror) >= 1, "medic receives unlock feed")
assert(drain_unlock_frames(captain, cap_mirror) >= 1, "captain receives unlock feed")

assert(console_data(sci, "no_rd").rd_present == false, "no RD active on round")
assert(console_data(sci, "sci_perm").can_manage_queue == false, "scientist cannot manage queue")
assert(console_data(medic, "medic_perm").can_manage_queue == false, "medic cannot manage queue")

-- Captain (`id_captain`) holds `station.supply` and files a supply request for
-- `stock_parts_t2` before `root` is unlocked: waits and names missing `root`.
press_request(captain, cap_mirror, "supply", "stock_parts_t2")
local t2_req = assert(find_queue_row(captain, "stock_parts_t2"), "supply request queued")
local t2_req_id = ui_controls.number(t2_req.id)
assert(t2_req.dept == "supply", "captain filed request under supply department")
assert(t2_req.status == "waiting", "unmet prereq starts in waiting status")
assert(t2_req.reason == "lunatic/tfs:research.queue.reason.missing_requirement", "missing requirement reason recorded")
local t2_missing = ui_controls.texts(t2_req.missing)
assert(#t2_missing == 1 and t2_missing[1] == "root", "waiting request names missing prereq root")
local cap_scope = assert(t.ui_document(captain, CHANNEL), "captain console scope")
local missing_ui = assert(
    ui_controls.find(captain, "/queue/item/" .. tostring(t2_req_id) .. "/missing", cap_scope),
    "missing prereq text rendered in queue UI"
)
assert(type(missing_ui.text) == "string" and #(missing_ui.text :: string) > 0, "missing prereq UI line is populated")
assert(#t.ledger_rows("lunatic/tfs:research_request_filed") == 1, "filed ledger row recorded")
local filed_0 = ledger_fields("lunatic/tfs:research_request_filed", 1)
assert(filed_0.dept == "supply" and filed_0.node == "stock_parts_t2", "filed ledger row names supply and stock_parts_t2")

-- Duplicate request for the same active node is cleanly refused.
press_request(captain, cap_mirror, "supply", "stock_parts_t2")
assert(
    console_data(captain, "dup_refusal").refusal == "lunatic/tfs:research.queue.refusal.duplicate",
    "duplicate active request refused"
)
assert(#t.ledger_rows("lunatic/tfs:research_request_filed") == 1, "duplicate refusal adds no ledger row")

-- Scientist files `root`; waiting `stock_parts_t2` ahead of it does NOT block `root`.
press_request(sci, sci_mirror, "science", "root")
assert(#t.ledger_rows("lunatic/tfs:research_request_filed") == 2, "root request filed")

-- First payment round (40 general): with no RD present, FCFS unlocks `root`
-- automatically and transitions `stock_parts_t2` from waiting to pending.
deposit_points(captain, core_id, { general = 40 })
drain_unlock_frames(sci, sci_mirror)
drain_unlock_frames(medic, medic_mirror)
drain_unlock_frames(captain, cap_mirror)
assert(sci_mirror.nodes.root.status == "unlocked", "root unlocks automatically FCFS with no RD")
assert(sci_mirror.balances[PTS_GENERAL] == 0, "40 general spent on root")
local t2_after_root = assert(find_queue_row(sci, "stock_parts_t2"), "stock_parts_t2 still queued")
assert(t2_after_root.status == "pending", "stock_parts_t2 moves from waiting to pending once root unlocks")
assert(#t.ledger_rows("lunatic/tfs:research_request_fulfilled") == 1, "root fulfillment recorded in ledger")
local ful_0 = ledger_fields("lunatic/tfs:research_request_fulfilled", 1)
assert(ful_0.node == "root" and ful_0.auto == true, "fulfilled ledger row marks automatic FCFS execution")

-- Queue `server_overclock` behind `stock_parts_t2`: FCFS unlocks `stock_parts_t2`
-- first on 80 general, then `server_overclock` on the next 80 general.
press_request(sci, sci_mirror, "science", "server_overclock")
local order_fcfs = active_node_order(sci)
assert(#order_fcfs == 2 and order_fcfs[1] == "stock_parts_t2" and order_fcfs[2] == "server_overclock", "FCFS order preserved")

deposit_points(captain, core_id, { general = 80 })
drain_unlock_frames(sci, sci_mirror)
assert(sci_mirror.nodes.stock_parts_t2.status == "unlocked", "FCFS unlocks head entry stock_parts_t2 first")
assert(sci_mirror.nodes.server_overclock.status == "available", "second entry waits for next payment round")

deposit_points(captain, core_id, { general = 80 })
drain_unlock_frames(sci, sci_mirror)
drain_unlock_frames(medic, medic_mirror)
drain_unlock_frames(captain, cap_mirror)
assert(sci_mirror.nodes.server_overclock.status == "unlocked", "FCFS unlocks server_overclock second")

-- Head-of-line general hold:
-- #1 `branch_throughput` (general, 160 sci/gen) -> costly head!
-- #2 `stock_parts_t3` (supply, 80 eng/gen + 40 sup/gen = 120) -> needs general!
-- #3 `server_cooling` (medical, 80 med/gen) -> paid PURELY with medical points!
press_request(sci, sci_mirror, "general", "branch_throughput")
press_request(captain, cap_mirror, "supply", "stock_parts_t3")
press_request(medic, medic_mirror, "medical", "server_cooling")

-- Deposit 130 general (enough for #2 at 120, NOT enough for #1 at 160) plus
-- 80 medical (fully covers #3 with zero general points).
deposit_points(captain, core_id, { general = 130, medical = 80 })
drain_unlock_frames(sci, sci_mirror)
drain_unlock_frames(medic, medic_mirror)
drain_unlock_frames(captain, cap_mirror)

assert(sci_mirror.nodes.branch_throughput.status == "available", "costly general head waits for 160 points")
assert(sci_mirror.nodes.stock_parts_t3.status == "available", "later general-funded request does NOT drain general pool")
assert(sci_mirror.nodes.server_cooling.status == "unlocked", "medical request paid purely with medical points STILL goes through")
assert(sci_mirror.balances[PTS_MEDICAL] == 0, "medical pool pays server_cooling completely")
assert(sci_mirror.balances[PTS_GENERAL] == 130, "general pool stays held at 130 for head request")
local t3_held = assert(find_queue_row(sci, "stock_parts_t3"), "stock_parts_t3 remains queued")
assert(t3_held.reason == "lunatic/tfs:research.queue.reason.holding_general", "held entry reports general hold reason")

-- Pick-1-of-2 choice auto-close:
-- `server_cooling` is now unlocked, so `captain` queues `branch_efficiency`
-- (sibling of `branch_throughput` in `compute_architecture`).
-- Depositing 30 more general completes `branch_throughput` (160) and
-- automatically closes `branch_efficiency` with an excluded reason + ledger row.
press_request(captain, cap_mirror, "supply", "branch_efficiency")
local eff_req = assert(find_queue_row(captain, "branch_efficiency"), "branch_efficiency queued")
local eff_req_id = ui_controls.number(eff_req.id)
assert(eff_req.status == "pending", "branch_efficiency starts pending after server_cooling unlocked")

local closed_before = #t.ledger_rows("lunatic/tfs:research_request_closed")
deposit_points(captain, core_id, { general = 30 })
drain_unlock_frames(sci, sci_mirror)
drain_unlock_frames(captain, cap_mirror)

assert(sci_mirror.nodes.branch_throughput.status == "unlocked", "branch_throughput unlocks once general reaches 160")
assert(sci_mirror.nodes.branch_efficiency.status == "excluded", "choice sibling becomes excluded")
local eff_closed = assert(find_queue_row(captain, "branch_efficiency"), "auto-closed sibling remains visible in queue readout")
assert(eff_closed.status == "closed", "excluded request is auto-closed")
assert(eff_closed.reason == "lunatic/tfs:research.queue.reason.excluded", "auto-closed request carries excluded reason")
assert(#t.ledger_rows("lunatic/tfs:research_request_closed") == closed_before + 1, "auto-close records ledger row")
local closed_row = ledger_fields("lunatic/tfs:research_request_closed", closed_before + 1)
assert(closed_row.node == "branch_efficiency", "auto-close ledger names branch_efficiency")
assert(closed_row.reason == "lunatic/tfs:research.queue.reason.excluded", "auto-close ledger records reason key")
assert(
    ui_controls.find(captain, "/queue/item/" .. tostring(eff_req_id) .. "/reason", cap_scope) ~= nil,
    "auto-close reason rendered in UI"
)
assert(#t.script_errors() == 0, "no script errors in no-RD queue bench")

-- ---------------------------------------------------------------
-- 3. Active RD + silicon refusal: reorder, approve (move to front),
--    refuse with custom reason (ledger + UI), silicon refusal
--    (`station_ai` + piloted `android_shell`), and non-RD refusal.
-- ---------------------------------------------------------------
local RD_WORLD = [==[(
    name: "research queue rd bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "########",
                "#G.....#",
                "#..o...#",
                "#......#",
                "#......#",
                "########",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "apn"),
                (4, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (4, 1, "player_spawn", { "jobs": "ai" }),
                (3, 4, "player_spawn", { "jobs": "research_director" }),
                (2, 3, "player_spawn", { "jobs": "scientist" }),
                (4, 3, "player_spawn", { "jobs": "medic" }),
            ],
            machines: [
                (5, 2, "research_core"),
                (3, 3, "research_console"),
            ],
            mobs: [
                (2, 4, "android_shell"),
            ],
            items: [
                (2, 3, "laptop"),
                (2, 4, "id_research_director"),
                (4, 4, "id_scientist"),
            ],
            links: [(4, 1, 5, 2), (4, 1, 3, 3)],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
        "........",
        "........",
    ],
)]==]

t.world(RD_WORLD, 0, "space_station")
local rd = t.join("research_director")
local sci2 = t.join("scientist")
local medic2 = t.join("medic")
local ai = t.join("ai")
local _ = t.received(rd)
local _ = t.received(sci2)
local _ = t.received(medic2)
t.run_seconds(1.0)

assert(assert(t.body(ai)).plan == "station_ai", "station AI joined on powered hub")
assert(t.ui(ai, CHANNEL) == nil, "station AI receives no research console access")

local core2_id = core_entity_id(rd, 5, 2)
local rd_mirror = new_mirror()
local sci2_mirror = new_mirror()
local medic2_mirror = new_mirror()

open_console(rd, 3, 3)
open_console(sci2, 3, 3)
open_console(medic2, 3, 3)
assert(drain_unlock_frames(rd, rd_mirror) >= 1, "RD receives unlock feed")
assert(drain_unlock_frames(sci2, sci2_mirror) >= 1, "sci2 receives unlock feed")
assert(drain_unlock_frames(medic2, medic2_mirror) >= 1, "medic2 receives unlock feed")

assert(console_data(rd, "rd_flag").rd_present == true, "active RD detected on round")
assert(console_data(rd, "rd_manage").can_manage_queue == true, "RD can manage queue")
assert(console_data(sci2, "sci2_manage").can_manage_queue == false, "scientist cannot manage queue")
assert(console_data(medic2, "medic2_manage").can_manage_queue == false, "medic cannot manage queue")

-- Unlock `root` directly so Tier 2 nodes are all available.
deposit_points(rd, core2_id, { general = 40 })
drain_unlock_frames(rd, rd_mirror)
press_unlock(rd, rd_mirror, "root")
drain_unlock_frames(rd, rd_mirror)
drain_unlock_frames(sci2, sci2_mirror)
drain_unlock_frames(medic2, medic2_mirror)
assert(rd_mirror.nodes.root.status == "unlocked", "RD unlocks root directly")

-- File 3 requests: `server_overclock` (#1), `server_cooling` (#2), `stock_parts_t2` (#3).
press_request(sci2, sci2_mirror, "science", "server_overclock")
press_request(medic2, medic2_mirror, "medical", "server_cooling")
press_request(rd, rd_mirror, "engineering", "stock_parts_t2")

local req_overclock_id = ui_controls.number(assert(find_queue_row(rd, "server_overclock")).id)
local req_cooling_id = ui_controls.number(assert(find_queue_row(rd, "server_cooling")).id)
local req_t2_id = ui_controls.number(assert(find_queue_row(rd, "stock_parts_t2")).id)

local sci2_scope = assert(t.ui_document(sci2, CHANNEL), "sci2 console scope")
assert(
    ui_controls.find(sci2, "/queue/item/" .. tostring(req_cooling_id) .. "/approve", sci2_scope) == nil,
    "non-RD scientist does not receive RD queue controls"
)

-- Silicon refusal: scientist pilots the adjacent `android_shell` silicon body
-- via `laptop` and attempts to use `research_console` -> refused (zero silicon bypass).
t.ui_close(sci2, CHANNEL)
t.run_ticks(2)
laptop.ready(sci2, 2, 3)
local shell_target = assert(t.target_at(sci2, 2, 4, "name:android shell"), "android shell visible")
t.click(sci2, 2, 4, shell_target)
t.run_ticks(2)
t.use_self(sci2)
t.run_ticks(2)
local desk_state = ui_controls.record(assert(t.ui(sci2), "laptop desktop open"))
local desk_script = if desk_state.script then ui_controls.record(desk_state.script) else desk_state
local android_uid: number? = nil
for _, app in ui_controls.rows(ui_controls.record(desk_script.data).apps) do
    if app.app_id == "android" then
        android_uid = ui_controls.number(app.uid)
    end
end
assert(android_uid ~= nil, "android.app downloaded onto laptop")
local lap_scope = assert(t.ui_document(sci2), "laptop scope")
t.ui_press(
    sci2,
    "doc/" .. tostring(lap_scope.document) .. "/" .. tostring(lap_scope.generation)
        .. "/app/" .. tostring(android_uid) .. "/launch"
)
t.run_ticks(3)
assert(t.remote(sci2) ~= nil, "remote piloting silicon android_shell")
local remote_console = assert(
    t.remote_target_at(sci2, 3, 3, "research console"),
    "research console visible from android_shell"
)
t.remote_click(sci2, 3, 3, remote_console)
t.run_ticks(3)
assert(t.ui(sci2, CHANNEL) == nil, "silicon android_shell has no bypass onto research console")
-- Even after picking up a dropped RD ID card, silicon android_shell is refused.
local remote_rd_id = assert(
    t.remote_target_at(sci2, 2, 4, "research director's ID card"),
    "dropped RD ID card visible to android_shell"
)
t.remote_click(sci2, 2, 4, remote_rd_id)
t.run_ticks(2)
t.remote_click(sci2, 3, 3, remote_console)
t.run_ticks(3)
assert(t.ui(sci2, CHANNEL) == nil, "silicon android_shell holding RD ID still has no bypass onto research console")
t.remote_drop(sci2)
t.run_ticks(2)
local close_scope = assert(t.ui_document(sci2), "laptop scope before close_app")
t.ui_press(
    sci2,
    "doc/" .. tostring(close_scope.document) .. "/" .. tostring(close_scope.generation) .. "/close_app"
)
t.run_ticks(2)
t.ui_close(sci2)
t.drop(sci2)
t.run_ticks(2)
open_console(sci2, 3, 3)
drain_unlock_frames(sci2, sci2_mirror)

-- RD reorders `stock_parts_t2` up (slot 3 -> 2), then back down (slot 2 -> 3).
press_reorder(rd, req_t2_id, "up")
local reordered = active_node_order(rd)
assert(
    #reordered == 3
        and reordered[1] == "server_overclock"
        and reordered[2] == "stock_parts_t2"
        and reordered[3] == "server_cooling",
    "RD move up swaps slots 3 and 2"
)
assert(#t.ledger_rows("lunatic/tfs:research_request_reordered") == 1, "reorder ledger row recorded")
local reord_0 = ledger_fields("lunatic/tfs:research_request_reordered", 1)
assert(
    reord_0.node == "stock_parts_t2"
        and tostring(reord_0.from_index) == "3"
        and tostring(reord_0.to_index) == "2",
    "reorder ledger records node and slot transition"
)

press_reorder(rd, req_t2_id, "down")
local restored = active_node_order(rd)
assert(
    #restored == 3
        and restored[1] == "server_overclock"
        and restored[2] == "server_cooling"
        and restored[3] == "stock_parts_t2",
    "RD move down restores original order"
)

-- RD approves `server_cooling`: moves to front and marks `approved = true`.
press_approve(rd, req_cooling_id)
local after_approve = active_node_order(rd)
assert(
    #after_approve == 3
        and after_approve[1] == "server_cooling"
        and after_approve[2] == "server_overclock"
        and after_approve[3] == "stock_parts_t2",
    "RD approve moves server_cooling to front of queue"
)
local cooling_row = assert(find_queue_row(rd, "server_cooling"), "approved row present")
assert(cooling_row.approved == true, "approved flag set")
local rd_scope = assert(t.ui_document(rd, CHANNEL), "RD console scope")
assert(
    ui_controls.find(rd, "/queue/item/" .. tostring(req_cooling_id) .. "/approved", rd_scope) ~= nil,
    "approved badge rendered in UI"
)
assert(#t.ledger_rows("lunatic/tfs:research_request_approved") == 1, "approve ledger row recorded")
assert(
    ledger_fields("lunatic/tfs:research_request_approved", 1).node == "server_cooling",
    "approve ledger names server_cooling"
)

-- Payment round of 80 general now unlocks RD-promoted `server_cooling` first!
deposit_points(rd, core2_id, { general = 80 })
drain_unlock_frames(rd, rd_mirror)
assert(rd_mirror.nodes.server_cooling.status == "unlocked", "RD-promoted head unlocks first on payment")
assert(rd_mirror.nodes.server_overclock.status == "available", "demoted request stays pending")

-- RD refuses `server_overclock` with a custom reason: ledger row + UI readout.
local refuse_text = "Save points for Tier 3"
press_refuse(rd, req_overclock_id, refuse_text)
assert(#t.ledger_rows("lunatic/tfs:research_request_refused") == 1, "refuse ledger row recorded")
local ref_row = ledger_fields("lunatic/tfs:research_request_refused", 1)
assert(ref_row.node == "server_overclock" and ref_row.reason == refuse_text, "refuse ledger records node and reason")

local refused_rd = assert(find_queue_row(rd, "server_overclock"), "refused request visible to RD")
assert(refused_rd.status == "refused" and refused_rd.reason == refuse_text, "RD view shows refused status and reason")
local refused_sci = assert(find_queue_row(sci2, "server_overclock"), "refused request visible to scientist")
assert(refused_sci.status == "refused" and refused_sci.reason == refuse_text, "scientist view shows refused status and reason")

local sci2_refuse_scope = assert(t.ui_document(sci2, CHANNEL), "sci2 scope after refusal")
local reason_node = assert(
    ui_controls.find(sci2, "/queue/item/" .. tostring(req_overclock_id) .. "/reason", sci2_refuse_scope),
    "refusal reason rendered in scientist UI"
)
assert(reason_node.text == refuse_text, "UI readout displays exact sanitized refusal reason")

-- Immediate RD downgrade on ID swap + immediate close on full ID drop:
-- RD picks up `id_scientist` first (retaining console view access) then drops
-- `id_research_director` -> console immediately revokes RD queue controls.
local approved_before_swap = #t.ledger_rows("lunatic/tfs:research_request_approved")
local id_target = assert(t.target_at(rd, 4, 4, "id_scientist"), "scientist ID card present")
t.click(rd, 4, 4, id_target)
t.run_ticks(2)
t.swap_hands(rd)
t.run_ticks(1)
t.unequip(rd, "id")
t.drop(rd)
t.run_ticks(3)

local after_swap = console_data(rd, "after_id_swap")
assert(after_swap.can_manage_queue == false, "console immediately revokes RD queue controls after ID swap")
assert(
    #t.ledger_rows("lunatic/tfs:research_request_approved") == approved_before_swap,
    "no spurious approvals on ID swap"
)
local t2_final = assert(find_queue_row(rd, "stock_parts_t2"), "stock_parts_t2 remains unapproved")
assert(t2_final.approved == false, "stock_parts_t2 stays unapproved after RD loses access")
local rd_post_scope = assert(t.ui_document(rd, CHANNEL), "console remains open with science access")
assert(
    ui_controls.find(rd, "/queue/item/" .. tostring(req_t2_id) .. "/approve", rd_post_scope) == nil,
    "RD approve button disappears immediately on ID loss"
)
-- Dropping the remaining scientist ID closes the console immediately.
t.swap_hands(rd)
t.drop(rd)
t.run_ticks(3)
assert(t.ui(rd, CHANNEL) == nil, "dropping all authorized IDs closes research console immediately")
assert(#t.script_errors() == 0, "no script errors in RD/silicon queue bench")
