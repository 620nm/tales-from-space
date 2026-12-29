-- Station research core, console, and first station unlock tree:
-- unit checks for tuning/palette/tree layout, RD direct unlock with split
-- payments and choice-group exclusion, scientist read-only refusal, device
-- network cut dropping console linkage, core destruction erasing progress,
-- and strict isolation between two cores on two separate device networks.
local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")

local CHANNEL = "research_console"
local TREE_ID = "lunatic/tfs:research.station"
local PTS_GENERAL = "lunatic/tfs:research.pts.general"
local PTS_ENGINEERING = "lunatic/tfs:research.pts.engineering"
local PTS_MEDICAL = "lunatic/tfs:research.pts.medical"
local PTS_SECURITY = "lunatic/tfs:research.pts.security"
local PTS_SUPPLY = "lunatic/tfs:research.pts.supply"
local PTS_SCIENCE = "lunatic/tfs:research.pts.science"

type NodeMirror = {
    display_index: number,
    id: string,
    status: string,
    rank: number,
    max_rank: number,
    affordable: boolean?,
}

type GroupMirror = {
    index: number,
    id: string,
    min: number,
    max: number?,
    selected: number,
}

type FeedMirror = {
    active: boolean,
    replaces: number,
    sets: number,
    clears: number,
    tree_id: string?,
    version: number?,
    show_affordable: boolean?,
    currency_by_index: { [number]: string },
    balances: { [string]: number },
    node_by_index: { [number]: NodeMirror },
    nodes: { [string]: NodeMirror },
    group_by_index: { [number]: GroupMirror },
    groups: { [string]: GroupMirror },
}

local function new_mirror(): FeedMirror
    return {
        active = false,
        replaces = 0,
        sets = 0,
        clears = 0,
        tree_id = nil,
        version = nil,
        show_affordable = nil,
        currency_by_index = {},
        balances = {},
        node_by_index = {},
        nodes = {},
        group_by_index = {},
        groups = {},
    }
end

local function apply_unlock_frames(mirror: FeedMirror, frames: { SpecJsonValue }): number
    local count = 0
    for _, raw in frames do
        local frame = ui_controls.record(raw)
        if frame.kind == "UnlockTreeSnapshot" then
            count += 1
            local op = ui_controls.text(frame.op)
            if op == "replace" then
                mirror.active = true
                mirror.replaces += 1
                table.clear(mirror.currency_by_index)
                table.clear(mirror.balances)
                table.clear(mirror.node_by_index)
                table.clear(mirror.nodes)
                table.clear(mirror.group_by_index)
                table.clear(mirror.groups)
                local snap = ui_controls.record(frame.value)
                mirror.tree_id = ui_controls.text(snap.tree_id)
                mirror.version = ui_controls.number(snap.version)
                mirror.show_affordable = snap.show_affordable == true
                for _, cur in ui_controls.rows(snap.currencies) do
                    local idx = ui_controls.number(cur.index)
                    local cid = ui_controls.text(cur.id)
                    mirror.currency_by_index[idx] = cid
                    mirror.balances[cid] = ui_controls.number(cur.balance)
                end
                for _, grp in ui_controls.rows(snap.groups) do
                    local idx = ui_controls.number(grp.index)
                    local gid = ui_controls.text(grp.id)
                    local entry: GroupMirror = {
                        index = idx,
                        id = gid,
                        min = ui_controls.number(grp.min),
                        max = if type(grp.max) == "number" then grp.max :: number else nil,
                        selected = ui_controls.number(grp.selected),
                    }
                    mirror.group_by_index[idx] = entry
                    mirror.groups[gid] = entry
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
                mirror.sets += 1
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
                if delta.groups ~= nil then
                    for _, grp in ui_controls.rows(delta.groups) do
                        local entry = mirror.group_by_index[ui_controls.number(grp.index)]
                        if entry ~= nil then
                            entry.selected = ui_controls.number(grp.selected)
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
                mirror.clears += 1
            end
        end
    end
    return count
end

local function drain_unlock_frames(player: number, mirror: FeedMirror): number
    return apply_unlock_frames(mirror, t.received(player, "UnlockTreeSnapshot"))
end

local function console_data(player: number, tag: string?): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, CHANNEL), "research console window open: " .. (tag or "?")))
    assert(panel.document == "script", "research console is a script document")
    return ui_controls.record(panel.data)
end

local function open_console(player: number, x: number, y: number): ()
    assert(t.hands(player).held == nil, "empty hand opens research console")
    t.click(player, x, y, assert(t.target_at(player, x, y, "research_console")))
    t.run_ticks(3)
end

local function script_action_index(player: number, action_id: string): number
    local panel = ui_controls.record(assert(t.ui(player, CHANNEL), "research console window open"))
    for idx, row in ui_controls.rows(panel.actions) do
        if row.id == action_id then
            return idx - 1
        end
    end
    error("missing script action on research console: " .. action_id)
end

local function press_unlock(player: number, node_id: string, mirror: FeedMirror?): ()
    local scope = assert(t.ui_document(player, CHANNEL), "console document scope")
    local prefix = "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
    if ui_controls.find(player, "/tree/unlock", scope) ~= nil and mirror ~= nil then
        local node = assert(mirror.nodes[node_id], "known unlock node: " .. node_id)
        t.ui_press(player, prefix .. "/tree/node/" .. tostring(node.display_index))
        t.ui_press(player, prefix .. "/tree/unlock")
    else
        local idx = script_action_index(player, "unlock")
        local base = prefix .. "/action/" .. tostring(idx)
        t.ui_edit(player, base .. "/value", node_id)
        t.ui_press(player, base .. "/send")
    end
    t.run_seconds(0.6)
end

local function press_refresh(player: number): ()
    local scope = assert(t.ui_document(player, CHANNEL), "console document scope")
    local prefix = "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
    local custom = ui_controls.find(player, "/refresh", scope)
    if custom ~= nil then
        t.ui_press(player, custom.id)
    else
        local idx = script_action_index(player, "refresh")
        t.ui_press(player, prefix .. "/action/" .. tostring(idx) .. "/send")
    end
    t.run_seconds(0.4)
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
    error("no unlock_attached ledger row matched research_core at " .. tostring(x) .. "," .. tostring(y))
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
    t.run_ticks(2)
end

local function walk(player: number, steps: { "north" | "south" | "east" | "west" }): ()
    for _, dir in steps do
        t.move(player, dir)
        t.run_ticks(6)
    end
end

-- ---------------------------------------------------------------
-- 1. Pure tuning & tree layout/palette unit checks
-- ---------------------------------------------------------------
local palette_mod = ui_controls.record(t.content_module("colors/palette"))
local tuning_mod = ui_controls.record(t.content_module("research/tuning"))
local tree_mod = ui_controls.record(t.content_module("research/tree"))

assert(tuning_mod.SERVICE == "research.core", "service name matches contract")
assert(tuning_mod.REPLY_KIND == "research.status", "reply kind matches contract")
assert(tuning_mod.TREE_ID == TREE_ID, "tree id matches contract")
assert(tuning_mod.TIER_1_COST == 40 and tuning_mod.TIER_5_COST == 200, "tg tier costs preserved")

local resolve_department = palette_mod.resolve_department :: (string) -> string
local department_hex = palette_mod.department_hex :: (string) -> string
local tree_dept_hex = tree_mod.department_hex :: (string) -> string
local tree_currency_hex = tree_mod.currency_hex :: (string) -> string
assert(resolve_department("general") == "generic", "palette resolves general -> generic")
assert(resolve_department("supply") == "cargo", "palette resolves supply -> cargo")
assert(resolve_department("ai") == "ai", "palette preserves ai")
assert(department_hex("general") == department_hex("generic"), "palette.department_hex resolves general")
assert(department_hex("supply") == department_hex("cargo"), "palette.department_hex resolves supply")
assert(tree_dept_hex("general") == department_hex("generic"), "general maps to generic hex")
assert(tree_dept_hex("supply") == department_hex("cargo"), "supply maps to cargo hex")
assert(tree_dept_hex("science") == department_hex("science"), "science reuses palette hex")
assert(tree_dept_hex("engineering") == department_hex("engineering"), "engineering reuses palette hex")
assert(tree_dept_hex("medical") == department_hex("medical"), "medical reuses palette hex")
assert(tree_dept_hex("security") == department_hex("security"), "security reuses palette hex")
assert(tree_currency_hex(PTS_GENERAL) == department_hex("generic"), "currency_hex resolves general")
assert(tree_currency_hex(PTS_SUPPLY) == department_hex("cargo"), "currency_hex resolves supply")
assert(tree_currency_hex("lunatic/tfs:research.pts.ai") == department_hex("ai"), "currency_hex resolves ai")

local seen_coords: { [string]: boolean } = {}
local nodes_list = ui_controls.rows(tuning_mod.NODES)
assert(#nodes_list == 8, "first station tree declares 8 nodes")
for _, node in nodes_list do
    local pos = ui_controls.record(node.pos)
    local x = ui_controls.number(pos.x)
    local y = ui_controls.number(pos.y)
    assert(x >= 0 and y >= 0 and x % 1 == 0 and y % 1 == 0, "node coords are non-negative integers")
    local coord_key = tostring(x) .. "," .. tostring(y)
    assert(not seen_coords[coord_key], "no overlapping node coordinates at " .. coord_key)
    seen_coords[coord_key] = true
end

-- ---------------------------------------------------------------
-- 2. Single lab network: access, RD unlock, split payment,
--    pick-1-of-2 choice group, scientist refusal, and network cut.
-- ---------------------------------------------------------------
local LAB_WORLD = [==[(
    name: "research lab bench",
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
                (3, 4, "player_spawn", { "jobs": "research_director" }),
                (2, 3, "player_spawn", { "jobs": "scientist" }),
                (4, 3, "player_spawn", { "jobs": "assistant" }),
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

t.world(LAB_WORLD, 0)
local rd = t.join("research_director")
local sci = t.join("scientist")
local assistant = t.join("assistant")
-- Arm wire-frame recording before opening any console window.
local _ = t.received(rd)
local _ = t.received(sci)
t.run_seconds(1.0)

local core_id = core_entity_id(rd, 5, 2)

-- Assistant lacks departmental/science access and cannot open the console.
open_console(assistant, 3, 3)
assert(t.ui(assistant, CHANNEL) == nil, "assistant is refused opening the research console")

-- Seed points onto the core (300 general, 50 engineering, 80 medical, 80 security).
deposit_points(rd, core_id, {
    general = 300,
    engineering = 50,
    medical = 80,
    security = 80,
})
assert(#t.ledger_rows("unlock_deposited") == 4, "four currency deposits recorded")

-- Scientist can open and inspect the live tree, but direct unlock is refused.
local sci_mirror = new_mirror()
open_console(sci, 3, 3)
local sci_data = console_data(sci)
assert(sci_data.kind == CHANNEL, "console view kind matches")
assert(sci_data.connected == true, "scientist sees console connected to core")
assert(sci_data.can_unlock == false, "scientist is read-only")
assert(type(sci_data.core_mac) == "string" and #(sci_data.core_mac :: string) > 0, "core MAC disclosed")
local sci_palette = ui_controls.record(sci_data.palette)
assert(sci_palette.general == department_hex("generic"), "console view carries palette hexes")
assert(sci_palette.supply == department_hex("cargo"), "console view maps supply to cargo hex")
assert(sci_palette.ai == department_hex("ai"), "console view carries ai palette hex")

assert(drain_unlock_frames(sci, sci_mirror) >= 1, "scientist receives UnlockTreeSnapshot on open")
assert(sci_mirror.active and sci_mirror.tree_id == TREE_ID, "scientist sees station tree")
assert(sci_mirror.balances[PTS_GENERAL] == 300, "scientist sees deposited general points")
assert(sci_mirror.nodes.root.status == "available", "root starts available")
assert(sci_mirror.nodes.root.affordable == true, "root is affordable with 300 general")

local acquired_before = #t.ledger_rows("unlock_acquired")
local sci_scope = assert(t.ui_document(sci, CHANNEL), "scientist console scope")
local sci_unlock_btn = assert(ui_controls.find(sci, "/tree/unlock", sci_scope), "scientist unlock button rendered")
assert(sci_unlock_btn.disabled == true, "scientist unlock button is disabled")
assert(#t.ledger_rows("unlock_acquired") == acquired_before, "scientist cannot unlock")
assert(sci_mirror.nodes.root.status == "available" and sci_mirror.balances[PTS_GENERAL] == 300, "points unspent after scientist check")

-- Research Director opens console, unlocks root (40 general), stock_parts_t2
-- (split 50 engineering + 30 general), server_overclock (80 security),
-- server_cooling (80 medical), and branch_throughput (160 general) excluding
-- branch_efficiency inside the pick-1-of-2 compute_architecture choice group.
local rd_mirror = new_mirror()
open_console(rd, 3, 3)
local rd_data = console_data(rd)
assert(rd_data.connected == true and rd_data.can_unlock == true, "RD opens console with unlock authority")
assert(drain_unlock_frames(rd, rd_mirror) >= 1, "RD receives initial UnlockTreeSnapshot")
assert(rd_mirror.active and rd_mirror.nodes.root.status == "available", "RD sees root available")

press_unlock(rd, "root", rd_mirror)
drain_unlock_frames(rd, rd_mirror)
assert(rd_mirror.nodes.root.status == "unlocked" and rd_mirror.nodes.root.rank == 1, "RD unlocks root")
assert(rd_mirror.balances[PTS_GENERAL] == 260, "unlocking root spends 40 general points")
assert(rd_mirror.nodes.stock_parts_t2.status == "available", "stock_parts_t2 becomes available after root")
assert(rd_mirror.nodes.server_overclock.status == "available", "server_overclock becomes available after root")
assert(rd_mirror.nodes.server_cooling.status == "available", "server_cooling becomes available after root")

local root_rows = t.ledger_rows("unlock_acquired")
assert(#root_rows == 1, "one unlock_acquired ledger row after root")
local root_row = ui_controls.record(root_rows[1])
assert(root_row.tree == TREE_ID and root_row.node == "root", "ledger names root unlock")

-- Split payment: engineering (50) drains first, general covers remaining 30.
press_unlock(rd, "stock_parts_t2", rd_mirror)
drain_unlock_frames(rd, rd_mirror)
assert(rd_mirror.nodes.stock_parts_t2.status == "unlocked", "RD unlocks Tier 2 stock parts")
assert(rd_mirror.balances[PTS_ENGINEERING] == 0, "engineering pool drains first")
assert(rd_mirror.balances[PTS_GENERAL] == 230, "general covers the remaining 30 points")
assert(rd_mirror.nodes.stock_parts_t3.status == "available", "Tier 3 stock parts opens next")

-- Unlock server branches and exercise pick-1-of-2 choice group exclusion.
press_unlock(rd, "server_overclock", rd_mirror)
drain_unlock_frames(rd, rd_mirror)
assert(rd_mirror.nodes.server_overclock.status == "unlocked" and rd_mirror.balances[PTS_SECURITY] == 0, "security points pay server_overclock")

press_unlock(rd, "server_cooling", rd_mirror)
drain_unlock_frames(rd, rd_mirror)
assert(rd_mirror.nodes.server_cooling.status == "unlocked" and rd_mirror.balances[PTS_MEDICAL] == 0, "medical points pay server_cooling")

press_unlock(rd, "branch_throughput", rd_mirror)
drain_unlock_frames(rd, rd_mirror)
assert(rd_mirror.nodes.branch_throughput.status == "unlocked", "RD picks branch_throughput")
assert(rd_mirror.balances[PTS_GENERAL] == 70, "branch_throughput spends 160 general points")
assert(rd_mirror.groups.compute_architecture.selected == 1, "choice group records 1 pick")
assert(rd_mirror.nodes.branch_efficiency.status == "excluded", "other choice-group member flips to excluded")

local before_excluded = #t.ledger_rows("unlock_acquired")
local rd_scope = assert(t.ui_document(rd, CHANNEL), "RD console scope")
local rd_prefix = "doc/" .. tostring(rd_scope.document) .. "/" .. tostring(rd_scope.generation)
t.ui_press(rd, rd_prefix .. "/tree/node/" .. tostring(rd_mirror.nodes.branch_efficiency.display_index))
local excl_btn = assert(ui_controls.find(rd, "/tree/unlock", rd_scope), "excluded unlock button rendered")
assert(excl_btn.disabled == true, "excluded sibling unlock button is disabled")
assert(#t.ledger_rows("unlock_acquired") == before_excluded, "excluded sibling cannot be unlocked")

-- Drop RD ID card while console is open: location change closes the console
-- immediately so subsequent core deposits emit zero frames to the ex-RD.
local before_drop = #t.ledger_rows("unlock_acquired")
t.unequip(rd, "id")
t.drop(rd)
t.run_ticks(2)
assert(t.ui(rd, CHANNEL) == nil, "dropping RD ID card immediately closes research console")
drain_unlock_frames(rd, rd_mirror)
deposit_points(rd, core_id, { general = 200 })
t.run_ticks(2)
assert(#t.received(rd, "UnlockTreeSnapshot") == 0, "ex-RD receives zero frames after ID drop")
assert(#t.ledger_rows("unlock_acquired") == before_drop, "no unlock acquired after dropping RD ID card")

-- Cut the device network by destroying the access point; scientist's open console loses its core.
drain_unlock_frames(sci, sci_mirror)
local ap_entity = assert(t.structure_at(4, 1), "access point present").entity
assert(t.destroy(ap_entity) == nil, "access point destroyed to sever device network")
t.run_seconds(0.5)
drain_unlock_frames(sci, sci_mirror)
assert(console_data(sci, "lab_cut").connected == false, "cutting the network disconnects the console")
assert(sci_mirror.clears >= 1 and not sci_mirror.active, "disconnecting clears the unlock feed")

local before_cut = #t.ledger_rows("unlock_acquired")
local sci_cut_scope = assert(t.ui_document(sci, CHANNEL), "scientist console remains open offline")
assert(ui_controls.find(sci, "/tree/unlock", sci_cut_scope) == nil, "unlock button disappears when disconnected")
assert(ui_controls.find(sci, "/offline", sci_cut_scope) ~= nil, "offline notice renders when disconnected")
press_refresh(sci)
assert(console_data(sci, "lab_cut_refresh").connected == false, "refresh keeps console disconnected after network cut")
assert(#t.ledger_rows("unlock_acquired") == before_cut, "no unlocks after network cut")
assert(#t.script_errors() == 0, "no script errors in single-lab spec")

-- ---------------------------------------------------------------
-- 3. Destroying the core loses all research; newly built core starts empty.
-- ---------------------------------------------------------------
local REBUILD_WORLD = [==[(
    name: "research core destruction bench",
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
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "apn"),
                (4, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (4, 2, "player_spawn", { "jobs": "research_director" }),
            ],
            machines: [
                (5, 2, "research_core"),
                (3, 3, "research_console"),
            ],
            items: [
                (4, 3, "laptop"),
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

t.world(REBUILD_WORLD, 0)
local rd2 = t.join("research_director")
local _ = t.received(rd2)
t.run_seconds(1.0)

local old_core_id = core_entity_id(rd2, 5, 2)
deposit_points(rd2, old_core_id, { general = 120 })

local mirror2 = new_mirror()
open_console(rd2, 3, 3)
local old_core_mac = ui_controls.text(console_data(rd2, "rebuild_open").core_mac)
drain_unlock_frames(rd2, mirror2)
press_unlock(rd2, "root", mirror2)
drain_unlock_frames(rd2, mirror2)
assert(mirror2.nodes.root.status == "unlocked" and mirror2.balances[PTS_GENERAL] == 80, "old core holds root unlock and remaining points")

-- Destroy the core; console clears its feed and goes offline.
local old_core_target = assert(t.target_at(rd2, 5, 2, "research_core"), "old core visible")
assert(t.destroy(old_core_target) == nil, "old research core destroyed")
t.run_seconds(0.5)
drain_unlock_frames(rd2, mirror2)
assert(t.machine_at(5, 2) == nil, "destroyed core is gone from tile")
assert(t.ui(rd2, CHANNEL) == nil, "destroying core closes console bound to dead carrier")
assert(not mirror2.active and mirror2.clears >= 1, "destroyed core clears unlock feed")

-- Build a fresh core on the same powered wired network; it starts empty.
t.staff_edit({
    Spawn = {
        kind = "machine",
        prototype = "research_core",
        pos = { x = 5, y = 2, z = 0 },
    },
})
t.run_seconds(1.0)
local rebuilt_machine = assert(t.machine_at(5, 2), "newly spawned core stands on tile")
assert(rebuilt_machine.id == "research_core", "rebuilt machine is research_core")
-- Pair the rebuilt core to the access point with a laptop, matching real play.
laptop.ready(rd2, 4, 3)
laptop.connect(rd2, 4, 1, "access_point")
laptop.unlock(rd2)
t.run_ticks(2)
local join_candidate: ui_controls.Option? = nil
for _, row in ui_controls.pressable(laptop.ui(rd2), "link_join") do
    local subject = row.subject
    if type(subject) ~= "table" or (subject :: { name: unknown }).name ~= "laptop" then
        join_candidate = row.option :: ui_controls.Option?
        break
    end
end
assert(join_candidate ~= nil, "rebuilt research core appears as joinable link candidate")
laptop.toggle(rd2, "link_join", join_candidate)
laptop.close(rd2)
t.drop(rd2)
t.run_seconds(0.5)
open_console(rd2, 3, 3)
drain_unlock_frames(rd2, mirror2)
local rebuilt_data = console_data(rd2, "rebuild_reconnected")
assert(rebuilt_data.connected == true, "console reconnects to newly built research core")
assert(ui_controls.text(rebuilt_data.core_mac) ~= old_core_mac, "new core has a distinct MAC")
assert(mirror2.active, "fresh core streams a new unlock feed")
assert(mirror2.nodes.root.status == "available" and mirror2.nodes.root.rank == 0, "newly built core has lost prior unlocks")
assert(mirror2.nodes.root.affordable == false, "newly built core starts with zero points")
assert(mirror2.balances[PTS_GENERAL] == 0, "general balance resets to 0 on new core")
assert(mirror2.balances[PTS_ENGINEERING] == 0, "engineering balance resets to 0 on new core")
assert(mirror2.balances[PTS_MEDICAL] == 0, "medical balance resets to 0 on new core")
assert(mirror2.balances[PTS_SECURITY] == 0, "security balance resets to 0 on new core")
assert(mirror2.balances[PTS_SUPPLY] == 0, "supply balance resets to 0 on new core")
assert(mirror2.balances[PTS_SCIENCE] == 0, "science balance resets to 0 on new core")
assert(#t.script_errors() == 0, "no script errors in core-destruction spec")

-- ---------------------------------------------------------------
-- 4. Two cores on two separate device networks stay strictly separate.
-- ---------------------------------------------------------------
local DUAL_WORLD = [==[(
    name: "two isolated research networks",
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
                "############",
                "#G.........#",
                "#..o....o..#",
                "#..........#",
                "#..........#",
                "############",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "apn"),
                (10, 2, "apn"),
                (3, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (8, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (3, 4, "player_spawn", { "jobs": "research_director" }),
                (7, 3, "player_spawn", { "jobs": "scientist" }),
            ],
            machines: [
                (2, 3, "research_core"),
                (3, 3, "research_console"),
                (8, 3, "research_console"),
                (9, 3, "research_core"),
            ],
            links: [
                (3, 1, 2, 3), (3, 1, 3, 3),
                (8, 1, 8, 3), (8, 1, 9, 3),
            ],
        ),
    ],
    roof: [
        "............",
        "............",
        "............",
        "............",
        "............",
        "............",
    ],
)]==]

t.world(DUAL_WORLD, 0)
local rd3 = t.join("research_director")
local sci3 = t.join("scientist")
local _ = t.received(rd3)
local _ = t.received(sci3)
t.run_seconds(1.0)

local core_a_id = core_entity_id(rd3, 2, 3)
local core_b_id = core_entity_id(sci3, 9, 3)
assert(core_a_id ~= core_b_id, "two distinct research cores exist")

deposit_points(rd3, core_a_id, { general = 200 })
deposit_points(rd3, core_b_id, { general = 100 })

local mirror_a = new_mirror()
local mirror_b = new_mirror()
open_console(rd3, 3, 3)
open_console(sci3, 8, 3)

local mac_a = ui_controls.text(console_data(rd3).core_mac)
local mac_b = ui_controls.text(console_data(sci3).core_mac)
assert(mac_a ~= mac_b, "Console A and Console B bind to two separate cores")

assert(drain_unlock_frames(rd3, mirror_a) >= 1, "Console A streams Core A")
assert(drain_unlock_frames(sci3, mirror_b) >= 1, "Console B streams Core B")
assert(mirror_a.balances[PTS_GENERAL] == 200, "Core A holds 200 general points")
assert(mirror_b.balances[PTS_GENERAL] == 100, "Core B holds 100 general points")

-- Unlock root on Core A via Console A; Console B and Core B stay untouched.
press_unlock(rd3, "root", mirror_a)
drain_unlock_frames(rd3, mirror_a)
assert(mirror_a.nodes.root.status == "unlocked" and mirror_a.balances[PTS_GENERAL] == 160, "Core A unlocks root and spends 40")

local leaked_b = drain_unlock_frames(sci3, mirror_b)
assert(leaked_b == 0, "Core A unlock emits zero feed updates on Console B")
press_refresh(sci3)
drain_unlock_frames(sci3, mirror_b)
assert(ui_controls.text(console_data(sci3).core_mac) == mac_b, "Console B stays bound to Core B")
assert(mirror_b.nodes.root.status == "available" and mirror_b.nodes.root.rank == 0, "Core B root stays locked/unbought")
assert(mirror_b.balances[PTS_GENERAL] == 100, "Core B balance remains 100")

-- RD walks to Console B and confirms Core B is completely independent.
t.ui_close(rd3, CHANNEL)
t.run_ticks(2)
walk(rd3, { "east", "east", "east", "east", "east" })
local rdx, rdy = t.pos(rd3)
assert(rdx == 8 and rdy == 4, "RD arrives south of Console B")
local rd_b_mirror = new_mirror()
open_console(rd3, 8, 3)
drain_unlock_frames(rd3, rd_b_mirror)
assert(ui_controls.text(console_data(rd3).core_mac) == mac_b, "RD at Console B sees Core B")
assert(rd_b_mirror.nodes.root.status == "available" and rd_b_mirror.nodes.root.rank == 0, "RD sees Core B root unbought")
assert(rd_b_mirror.balances[PTS_GENERAL] == 100, "RD sees Core B still holds 100 general")
assert(#t.script_errors() == 0, "no script errors in dual-network isolation spec")
