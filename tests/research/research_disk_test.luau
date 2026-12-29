-- Station research backup disks (`.rd`):
-- pure encode/decode checks, RD-gated save/load on `research_core`'s floppy
-- slot, destroying a core with vs without a backup floppy (points never
-- restored), copying `.rd` across floppies at `programming_terminal` while
-- enforcing non-creatable/non-editable/no-source-tab UI, and reporting every
-- unrecognized/corrupted/foreign line without corrupting valid imports.
local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")
local ui_files = require("@helpers/ui_files")

local CONSOLE_CHANNEL = "research_console"
local CORE_CHANNEL = "research_core"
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

type FeedMirror = {
    active: boolean,
    replaces: number,
    sets: number,
    clears: number,
    tree_id: string?,
    currency_by_index: { [number]: string },
    balances: { [string]: number },
    node_by_index: { [number]: NodeMirror },
    nodes: { [string]: NodeMirror },
}

local function new_mirror(): FeedMirror
    return {
        active = false,
        replaces = 0,
        sets = 0,
        clears = 0,
        tree_id = nil,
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
                mirror.replaces += 1
                table.clear(mirror.currency_by_index)
                table.clear(mirror.balances)
                table.clear(mirror.node_by_index)
                table.clear(mirror.nodes)
                local snap = ui_controls.record(frame.value)
                mirror.tree_id = ui_controls.text(snap.tree_id)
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

local function has_message(messages: { string }, needle: string): boolean
    for _, line in messages do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function said(player: number, needle: string): boolean
    return has_message(t.messages(player), needle)
end

local function assert_all_balances_zero(mirror: FeedMirror, label: string): ()
    assert(mirror.balances[PTS_GENERAL] == 0, label .. ": general balance is 0")
    assert(mirror.balances[PTS_ENGINEERING] == 0, label .. ": engineering balance is 0")
    assert(mirror.balances[PTS_MEDICAL] == 0, label .. ": medical balance is 0")
    assert(mirror.balances[PTS_SECURITY] == 0, label .. ": security balance is 0")
    assert(mirror.balances[PTS_SUPPLY] == 0, label .. ": supply balance is 0")
    assert(mirror.balances[PTS_SCIENCE] == 0, label .. ": science balance is 0")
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
    t.run_ticks(2)
end

local function open_console(player: number, x: number, y: number): ()
    assert(t.hands(player).held == nil, "empty hand opens research console")
    t.click(player, x, y, assert(t.target_at(player, x, y, "research_console")))
    t.run_ticks(3)
end

local function console_data(player: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, CONSOLE_CHANNEL), "research console open"))
    assert(panel.document == "script", "research console is a script document")
    return ui_controls.record(panel.data)
end

local function press_unlock(player: number, node_id: string, mirror: FeedMirror): ()
    local scope = assert(t.ui_document(player, CONSOLE_CHANNEL), "console document scope")
    local prefix = "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
    local node = assert(mirror.nodes[node_id], "known unlock node: " .. node_id)
    t.ui_press(player, prefix .. "/tree/node/" .. tostring(node.display_index))
    t.ui_press(player, prefix .. "/tree/unlock")
    t.run_seconds(0.6)
end

local function open_core_panel(player: number, x: number, y: number): ()
    assert(t.hands(player).held == nil, "empty hand opens research core drive panel")
    t.click(player, x, y, assert(t.target_at(player, x, y, "research_core")))
    t.run_ticks(3)
end

local function press_core_action(player: number, action_id: string): ()
    local panel = ui_controls.record(assert(t.ui(player, CORE_CHANNEL), "research core panel open"))
    local scope = assert(t.ui_document(player, CORE_CHANNEL), "core panel scope")
    local prefix = "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
    for idx, row in ui_controls.rows(panel.actions) do
        if row.id == action_id then
            t.ui_press(player, prefix .. "/action/" .. tostring(idx - 1))
            t.run_ticks(4)
            return
        end
    end
    error("missing action on research core panel: " .. action_id)
end

local function pair_rebuilt_core(player: number, laptop_x: number, laptop_y: number): ()
    laptop.ready(player, laptop_x, laptop_y)
    laptop.connect(player, 4, 1, "access_point")
    laptop.unlock(player)
    t.run_ticks(2)
    local join_candidate: ui_controls.Option? = nil
    for _, row in ui_controls.pressable(laptop.ui(player), "link_join") do
        local subject = row.subject
        if type(subject) ~= "table" or (subject :: { name: unknown }).name ~= "laptop" then
            join_candidate = row.option :: ui_controls.Option?
            break
        end
    end
    assert(join_candidate ~= nil, "rebuilt research core appears as joinable link candidate")
    laptop.toggle(player, "link_join", join_candidate)
    laptop.close(player)
    t.drop(player)
    t.run_seconds(0.5)
end

local function destroy_and_rebuild_core(player: number, laptop_x: number, laptop_y: number): ()
    local old_core = assert(t.target_at(player, 5, 2, "research_core"), "old research core visible")
    assert(t.destroy(old_core) == nil, "old research core destroyed")
    t.run_seconds(0.5)
    assert(t.machine_at(5, 2) == nil, "destroyed core left tile")
    t.staff_edit({
        Spawn = {
            kind = "machine",
            prototype = "research_core",
            pos = { x = 5, y = 2, z = 0 },
        },
    })
    t.run_seconds(1.0)
    local rebuilt = assert(t.machine_at(5, 2), "rebuilt research core stands on tile")
    assert(rebuilt.id == "research_core", "rebuilt machine is research_core")
    pair_rebuilt_core(player, laptop_x, laptop_y)
end

local function walk(player: number, steps: { "north" | "south" | "east" | "west" }): ()
    for _, dir in steps do
        t.move(player, dir)
        t.run_ticks(6)
    end
end

local function file_address(row: ui_controls.Record): string
    return ui_controls.text(row.store)
        .. ":"
        .. tostring(row.uid)
        .. ":"
        .. ui_controls.text(row.binding)
end

local function find_file_row(
    panel: ui_controls.Record,
    store: string,
    name: string,
    ext: string
): ui_controls.Record?
    for _, row in ui_controls.rows(panel.files) do
        if row.store == store and row.name == name and row.ext == ext then
            return row
        end
    end
    return nil
end

-- ---------------------------------------------------------------
-- 1. Pure `research/disk` format encode/decode unit checks
-- ---------------------------------------------------------------
local disk_mod = ui_controls.record(t.content_module("research/disk"))
local encode_fn = disk_mod.encode :: ({ [string]: number }) -> (string, number)
local decode_fn = disk_mod.decode :: (string) -> {
    version: number,
    unlocked: { [string]: number },
    unlocked_count: number,
    unrecognized: { string },
}?

assert(disk_mod.EXT == "rd", "disk extension is rd")
assert(disk_mod.HEADER == "RD1", "disk header is RD1")

local encoded, encoded_count = encode_fn({
    stock_parts_t2 = 1,
    root = 1,
    server_overclock = 2,
})
assert(encoded_count == 3, "encoded count matches 3 unlocks")
assert(
    encoded == "RD1\nroot\nserver_overclock:2\nstock_parts_t2\n",
    "canonical sorted RD1 encoding: " .. encoded
)
local decoded = assert(decode_fn(encoded), "valid RD1 round-trips cleanly")
assert(decoded.unlocked_count == 3 and #decoded.unrecognized == 0, "clean decode has zero unrecognized lines")
assert(decoded.unlocked.root == 1, "root rank 1 preserved")
assert(decoded.unlocked.stock_parts_t2 == 1, "stock_parts_t2 rank 1 preserved")
assert(decoded.unlocked.server_overclock == 2, "rank > 1 preserved")

-- 150-node synthetic tree fits comfortably inside 8192-byte file cap.
local big_set: { [string]: number } = {}
for idx = 1, 150 do
    big_set[string.format("station_tech_node_%03d", idx)] = if idx % 10 == 0 then 2 else 1
end
local big_body, big_count = encode_fn(big_set)
assert(big_count == 150, "encoded all 150 synthetic nodes")
assert(#big_body < 8192, "150 nodes fit well within 8192-byte file cap (" .. tostring(#big_body) .. " B)")
local big_decoded = assert(decode_fn(big_body), "150-node payload decodes")
assert(big_decoded.unlocked_count == 150 and #big_decoded.unrecognized == 0, "all 150 nodes decoded cleanly")

-- Invalid headers and unknown/AI/points lines.
assert(decode_fn("") == nil, "empty body rejected")
assert(decode_fn("RD2\nroot\n") == nil, "unknown version header rejected")
assert(decode_fn("AI1\nroot\n") == nil, "foreign AI header rejected")

local mixed = assert(
    decode_fn("RD1\nroot\npoints:general=999\nlunatic/tfs:research.ai:override\nroot:0\nCORRUPT LINE!!!\nstock_parts_t2\n"),
    "mixed RD1 payload parses valid lines while capturing unrecognized lines"
)
assert(mixed.unlocked_count == 2 and mixed.unlocked.root == 1 and mixed.unlocked.stock_parts_t2 == 1, "valid nodes retained")
assert(#mixed.unrecognized == 4, "all 4 invalid/points/AI lines reported as unrecognized")

-- ---------------------------------------------------------------
-- Shared lab world with core, console, programming terminal, laptop, and floppies
-- ---------------------------------------------------------------
local DISK_WORLD = [==[(
    name: "research disk bench",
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
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "apn"),
                (4, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (4, 2, "player_spawn", { "jobs": "research_director" }),
                (4, 3, "player_spawn", { "jobs": "scientist" }),
            ],
            machines: [
                (3, 1, "programming_terminal"),
                (5, 2, "research_core"),
                (3, 3, "research_console"),
            ],
            items: [
                (3, 2, "laptop"),
                (5, 3, "floppy_disk"),
                (5, 1, "floppy_disk"),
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

-- ---------------------------------------------------------------
-- 2. Save unlocks to floppy -> destroy core -> rebuild & pair ->
--    load floppy restores unlocks while points remain 0 (+ RD guard).
-- ---------------------------------------------------------------
t.world(DISK_WORLD, 0)
local rd = t.join("research_director")
local sci = t.join("scientist")
local _ = t.received(rd)
t.run_seconds(3.0)

local core_id_1 = core_entity_id(rd, 5, 2)
deposit_points(rd, core_id_1, { general = 200, engineering = 50 })

local mirror_1 = new_mirror()
open_console(rd, 3, 3)
drain_unlock_frames(rd, mirror_1)
press_unlock(rd, "root", mirror_1)
press_unlock(rd, "stock_parts_t2", mirror_1)
drain_unlock_frames(rd, mirror_1)
assert(mirror_1.nodes.root.status == "unlocked", "root unlocked on original core")
assert(mirror_1.nodes.stock_parts_t2.status == "unlocked", "stock_parts_t2 unlocked on original core")
assert(mirror_1.balances[PTS_GENERAL] == 130, "original core still holds 130 unspent general points")
t.ui_close(rd, CONSOLE_CHANNEL)
t.run_ticks(2)

-- Insert floppy #1 into research_core.
t.click(rd, 5, 3, assert(t.target_at(rd, 5, 3, "floppy_disk")))
t.run_ticks(2)
t.click(rd, 5, 2, assert(t.target_at(rd, 5, 2, "research_core")))
t.run_ticks(3)
assert(t.hands(rd).held == nil, "floppy inserted into research_core drive")

-- Scientist lacks RD access and is refused saving or loading.
open_core_panel(sci, 5, 2)
press_core_action(sci, "save")
assert(said(sci, "Only the Research Director"), "scientist refused saving research disk")
press_core_action(sci, "load")
t.ui_close(sci, CORE_CHANNEL)
t.run_ticks(2)

-- RD saves unlocks to the inserted floppy, ejects it, and drops it safely.
open_core_panel(rd, 5, 2)
press_core_action(rd, "save")
assert(said(rd, "Saved 2 research unlocks to floppy disk."), "RD saves 2 unlocks to floppy")
press_core_action(rd, "eject")
assert(t.hands(rd).held == "floppy_disk", "floppy ejected back into RD hand")
t.ui_close(rd, CORE_CHANNEL)
t.drop(rd)
t.run_ticks(2)

-- Destroy core and rebuild + pair a fresh core via laptop.
destroy_and_rebuild_core(rd, 3, 2)

-- Fresh core starts empty with zero points; file queued requests for `root`
-- and `stock_parts_t3` so `disk.load` must reconcile queue entries immediately.
local rebuilt_mirror = new_mirror()
open_console(rd, 3, 3)
drain_unlock_frames(rd, rebuilt_mirror)
assert(rebuilt_mirror.active and rebuilt_mirror.tree_id == TREE_ID, "rebuilt core streams station tree")
assert(rebuilt_mirror.nodes.root.status == "available" and rebuilt_mirror.nodes.root.rank == 0, "fresh core starts without unlocks")
assert_all_balances_zero(rebuilt_mirror, "fresh core before load")

local function queue_row_for(player: number, node_id: string): ui_controls.Record?
    for _, row in ui_controls.rows(console_data(player).queue or {}) do
        if row.node == node_id then
            return row
        end
    end
    return nil
end

local function file_console_request(player: number, mirror: FeedMirror, dept: string, node_id: string): ()
    local scope = assert(t.ui_document(player, CONSOLE_CHANNEL), "console scope for request")
    local prefix = "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
    local node = assert(mirror.nodes[node_id], "known request node: " .. node_id)
    t.ui_press(player, prefix .. "/tree/node/" .. tostring(node.display_index))
    t.run_ticks(1)
    t.ui_edit(player, prefix .. "/queue/dept", dept)
    t.ui_press(player, prefix .. "/queue/dept", "change")
    t.run_ticks(1)
    t.ui_press(player, prefix .. "/queue/request")
    t.run_seconds(0.6)
end

file_console_request(rd, rebuilt_mirror, "science", "root")
file_console_request(rd, rebuilt_mirror, "engineering", "stock_parts_t3")
assert(assert(queue_row_for(rd, "root")).status == "pending", "queued root starts pending before disk load")
assert(assert(queue_row_for(rd, "stock_parts_t3")).status == "waiting", "queued t3 starts waiting before disk load")
t.ui_close(rd, CONSOLE_CHANNEL)
t.run_ticks(2)

-- Insert saved floppy into fresh core and load via console toolbar (`disk_load`).
t.click(rd, 4, 2, assert(t.target_at(rd, 4, 2, "floppy_disk")))
t.run_ticks(2)
t.click(rd, 5, 2, assert(t.target_at(rd, 5, 2, "research_core")))
t.run_ticks(3)
open_console(rd, 3, 3)
drain_unlock_frames(rd, rebuilt_mirror)
assert(console_data(rd).disk_loaded == true, "console sees floppy loaded in linked core")
local c_scope = assert(t.ui_document(rd, CONSOLE_CHANNEL), "console document scope")
local load_btn = assert(ui_controls.find(rd, "/disk-load", c_scope), "console exposes disk load button when floppy seated")
t.ui_press(rd, load_btn.id)
t.run_seconds(0.6)
drain_unlock_frames(rd, rebuilt_mirror)
assert(said(rd, "Loaded 2 research unlocks from floppy disk."), "RD informed of 2 restored unlocks")
assert(rebuilt_mirror.nodes.root.status == "unlocked" and rebuilt_mirror.nodes.root.rank == 1, "root restored from floppy")
assert(
    rebuilt_mirror.nodes.stock_parts_t2.status == "unlocked" and rebuilt_mirror.nodes.stock_parts_t2.rank == 1,
    "stock_parts_t2 restored from floppy"
)
assert(rebuilt_mirror.nodes.stock_parts_t3.status == "available", "dependent node opens after restore")
assert(assert(queue_row_for(rd, "root")).status == "unlocked", "disk.load reconciles queued root to unlocked immediately")
assert(assert(queue_row_for(rd, "stock_parts_t3")).status == "pending", "disk.load reconciles waiting t3 to pending immediately")
assert_all_balances_zero(rebuilt_mirror, "restored core keeps points at 0")
assert(#t.script_errors() == 0, "no script errors in backup/restore scenario")

-- ---------------------------------------------------------------
-- 3. Destroy core with NO floppy backup -> research is lost.
-- ---------------------------------------------------------------
t.world(DISK_WORLD, 0)
local rd_no_bak = t.join("research_director")
local _ = t.received(rd_no_bak)
t.run_seconds(3.0)

local core_id_2 = core_entity_id(rd_no_bak, 5, 2)
deposit_points(rd_no_bak, core_id_2, { general = 120 })
local no_bak_mirror = new_mirror()
open_console(rd_no_bak, 3, 3)
drain_unlock_frames(rd_no_bak, no_bak_mirror)
press_unlock(rd_no_bak, "root", no_bak_mirror)
drain_unlock_frames(rd_no_bak, no_bak_mirror)
assert(no_bak_mirror.nodes.root.status == "unlocked", "root unlocked before unbacked destruction")
t.ui_close(rd_no_bak, CONSOLE_CHANNEL)
t.run_ticks(2)

destroy_and_rebuild_core(rd_no_bak, 3, 2)

local lost_mirror = new_mirror()
open_console(rd_no_bak, 3, 3)
drain_unlock_frames(rd_no_bak, lost_mirror)
assert(lost_mirror.nodes.root.status == "available" and lost_mirror.nodes.root.rank == 0, "research lost without backup floppy")
assert_all_balances_zero(lost_mirror, "unbacked rebuilt core has zero points")
assert(#t.script_errors() == 0, "no script errors in unbacked-loss scenario")

-- ---------------------------------------------------------------
-- 4. Copy `.rd` floppy at programming_terminal onto a second floppy,
--    verify non-creatable & source-tab-suppressed UI, then load copy
--    into a fresh core.
-- ---------------------------------------------------------------
t.world(DISK_WORLD, 0)
local rd_copy = t.join("research_director")
local _ = t.received(rd_copy)
t.run_seconds(3.0)

local core_id_3 = core_entity_id(rd_copy, 5, 2)
deposit_points(rd_copy, core_id_3, { general = 200, engineering = 50 })
local copy_mirror = new_mirror()
open_console(rd_copy, 3, 3)
drain_unlock_frames(rd_copy, copy_mirror)
press_unlock(rd_copy, "root", copy_mirror)
press_unlock(rd_copy, "stock_parts_t2", copy_mirror)
t.ui_close(rd_copy, CONSOLE_CHANNEL)
t.run_ticks(2)

-- Save onto floppy #1 and eject.
t.click(rd_copy, 5, 3, assert(t.target_at(rd_copy, 5, 3, "floppy_disk")))
t.run_ticks(2)
t.click(rd_copy, 5, 2, assert(t.target_at(rd_copy, 5, 2, "research_core")))
t.run_ticks(3)
open_core_panel(rd_copy, 5, 2)
press_core_action(rd_copy, "save")
press_core_action(rd_copy, "eject")
t.ui_close(rd_copy, CORE_CHANNEL)
t.run_ticks(2)

-- Insert floppy #1 into programming_terminal at (3, 1).
t.click(rd_copy, 3, 1, assert(t.target_at(rd_copy, 3, 1, "programming_terminal")))
t.run_ticks(3)
assert(t.hands(rd_copy).held == nil, "floppy #1 inserted into programming terminal")
t.click(rd_copy, 3, 1, assert(t.target_at(rd_copy, 3, 1, "programming_terminal")))
t.run_ticks(3)

local term_ui = ui_controls.state(rd_copy)
local host_create = ui_controls.texts(ui_controls.record(term_ui.create).host)
local media_create = ui_controls.texts(ui_controls.record(term_ui.create).media)
for _, ext in host_create do
    assert(ext ~= "rd", ".rd is not creatable on host store")
end
for _, ext in media_create do
    assert(ext ~= "rd", ".rd is not creatable on media store")
end

local orig_rd_row = assert(
    find_file_row(term_ui, "media", "research_backup", "rd"),
    "research_backup.rd listed on floppy #1"
)
local orig_rd_addr = file_address(orig_rd_row)

-- Open `.rd` in terminal: read-only preview, no Source/Edit mode tab, no Save or Rename.
ui_files.address(rd_copy, orig_rd_addr, "open")
t.run_ticks(2)
local term_scope = assert(t.ui_document(rd_copy), "programming terminal document scope")
assert(ui_controls.find(rd_copy, "/editor/read-only", term_scope) ~= nil, ".rd shows read-only indicator")
assert(ui_controls.find(rd_copy, "/reader", term_scope) ~= nil, ".rd renders read-only preview")
assert(ui_controls.find(rd_copy, "/editor/mode", term_scope) == nil, ".rd suppresses Source/Edit mode tabs")
assert(ui_controls.find(rd_copy, "/editor/save", term_scope) == nil, ".rd hides Save control")
assert(ui_controls.find(rd_copy, "/editor/name", term_scope) == nil, ".rd hides Rename control")

-- Copy floppy #1 -> terminal host store, then eject floppy #1 and stash it at (2, 2).
ui_files.address(rd_copy, orig_rd_addr, "copy")
t.run_seconds(0.6)
term_ui = ui_controls.state(rd_copy)
assert(
    find_file_row(term_ui, "host", "research_backup", "rd") ~= nil,
    "research_backup.rd copied to programming terminal"
)
ui_controls.press(rd_copy, "/drive/media/eject")
t.run_ticks(3)
assert(t.hands(rd_copy).held == "floppy_disk", "floppy #1 ejected from terminal")
t.ui_close(rd_copy)
t.run_ticks(2)

walk(rd_copy, { "west", "west" })
t.drop(rd_copy)
t.run_ticks(2)
walk(rd_copy, { "east", "east" })
local copy_x, copy_y = t.pos(rd_copy)
assert(copy_x == 4 and copy_y == 2, "RD returned to lab bench after stashing floppy #1")

-- Pick up blank floppy #2 from (5, 1), insert into terminal, copy host -> floppy #2, eject.
t.click(rd_copy, 5, 1, assert(t.target_at(rd_copy, 5, 1, "floppy_disk")))
t.run_ticks(2)
t.click(rd_copy, 3, 1, assert(t.target_at(rd_copy, 3, 1, "programming_terminal")))
t.run_ticks(3)
t.click(rd_copy, 3, 1, assert(t.target_at(rd_copy, 3, 1, "programming_terminal")))
t.run_ticks(3)
term_ui = ui_controls.state(rd_copy)
local host_rd_row = assert(
    find_file_row(term_ui, "host", "research_backup", "rd"),
    "research_backup.rd remains on programming terminal after reopen"
)
ui_files.address(rd_copy, file_address(host_rd_row), "copy")
t.run_seconds(0.6)
term_ui = ui_controls.state(rd_copy)
assert(
    find_file_row(term_ui, "media", "research_backup", "rd") ~= nil,
    "research_backup.rd copied onto floppy #2"
)
ui_controls.press(rd_copy, "/drive/media/eject")
t.run_ticks(3)
assert(t.hands(rd_copy).held == "floppy_disk", "floppy #2 ejected into hand")
t.ui_close(rd_copy)
t.drop(rd_copy)
t.run_ticks(2)

-- Destroy core, rebuild & pair, insert copied floppy #2, load via core panel.
destroy_and_rebuild_core(rd_copy, 3, 2)
t.click(rd_copy, 4, 2, assert(t.target_at(rd_copy, 4, 2, "floppy_disk")))
t.run_ticks(2)
t.click(rd_copy, 5, 2, assert(t.target_at(rd_copy, 5, 2, "research_core")))
t.run_ticks(3)
open_core_panel(rd_copy, 5, 2)
press_core_action(rd_copy, "load")
assert(said(rd_copy, "Loaded 2 research unlocks from floppy disk."), "copied floppy restores 2 unlocks via core panel")
t.ui_close(rd_copy, CORE_CHANNEL)
t.run_ticks(2)

local copied_mirror = new_mirror()
open_console(rd_copy, 3, 3)
drain_unlock_frames(rd_copy, copied_mirror)
assert(copied_mirror.nodes.root.status == "unlocked", "root restored from copied floppy")
assert(copied_mirror.nodes.stock_parts_t2.status == "unlocked", "stock_parts_t2 restored from copied floppy")
assert_all_balances_zero(copied_mirror, "copied floppy restores zero points")
assert(#t.script_errors() == 0, "no script errors in terminal copy scenario")

-- ---------------------------------------------------------------
-- 5. Corrupted/unrecognized lines & foreign headers reported without
--    corrupting valid imports or injecting points/AI trees.
-- ---------------------------------------------------------------
local CORRUPT_WORLD = [==[(
    name: "corrupt research disk bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    files: {
        "corrupt_rd": (
            name: "corrupt_backup",
            ext: "rd",
            body: r#"RD1
root
stock_parts_t2
unknown_future_node
points:general=999
lunatic/tfs:research.ai:override
CORRUPT LINE!!!
"#,
        ),
        "bad_header_rd": (
            name: "bad_header",
            ext: "rd",
            body: r#"AI1
root
"#,
        ),
    },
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
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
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
                (5, 1, "floppy_disk", { "file.bad_header_rd": true }),
                (5, 3, "floppy_disk", { "file.corrupt_rd": true }),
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

t.world(CORRUPT_WORLD, 0)
local rd_corrupt = t.join("research_director")
local _ = t.received(rd_corrupt)
t.run_seconds(3.0)

-- Foreign/bad header (`AI1`) refuses cleanly without applying any unlock.
t.click(rd_corrupt, 5, 1, assert(t.target_at(rd_corrupt, 5, 1, "floppy_disk")))
t.run_ticks(2)
t.click(rd_corrupt, 5, 2, assert(t.target_at(rd_corrupt, 5, 2, "research_core")))
t.run_ticks(3)
open_core_panel(rd_corrupt, 5, 2)
press_core_action(rd_corrupt, "load")
assert(
    said(rd_corrupt, "The research backup file format is not recognized."),
    "bad/foreign header refused cleanly"
)
assert(#t.ledger_rows("unlock_granted") == 0, "bad header grants nothing")
press_core_action(rd_corrupt, "eject")
t.ui_close(rd_corrupt, CORE_CHANNEL)
t.run_ticks(2)
walk(rd_corrupt, { "west", "west" })
t.drop(rd_corrupt)
t.run_ticks(2)
walk(rd_corrupt, { "east", "east" })
local corrupt_x, corrupt_y = t.pos(rd_corrupt)
assert(corrupt_x == 4 and corrupt_y == 2, "RD returned to lab bench after stashing bad-header disk")

-- Mixed valid + corrupted/unrecognized/points/AI lines: valid nodes import,
-- every bad line is reported, and points remain 0.
t.click(rd_corrupt, 5, 3, assert(t.target_at(rd_corrupt, 5, 3, "floppy_disk")))
t.run_ticks(2)
t.click(rd_corrupt, 5, 2, assert(t.target_at(rd_corrupt, 5, 2, "research_core")))
t.run_ticks(3)
open_core_panel(rd_corrupt, 5, 2)
press_core_action(rd_corrupt, "load")
t.ui_close(rd_corrupt, CORE_CHANNEL)
t.run_ticks(2)

local corrupt_msgs = t.messages(rd_corrupt)
local joined_msgs = table.concat(corrupt_msgs, " | ")
assert(
    has_message(corrupt_msgs, "Skipped unrecognized research disk line: points:general=999"),
    "points line reported as unrecognized; got: " .. joined_msgs
)
assert(
    has_message(corrupt_msgs, "Skipped unrecognized research disk line: lunatic/tfs:research.ai:override"),
    "AI tree line reported as unrecognized; got: " .. joined_msgs
)
assert(
    has_message(corrupt_msgs, "Skipped unrecognized research disk line: CORRUPT LINE!!!"),
    "corrupt line reported as unrecognized; got: " .. joined_msgs
)
assert(
    has_message(corrupt_msgs, "Skipped unrecognized research disk line: unknown_future_node"),
    "unknown node id reported as unrecognized; got: " .. joined_msgs
)
assert(
    has_message(corrupt_msgs, "Loaded 2 research unlocks from floppy disk."),
    "valid unlocks still imported cleanly; got: " .. joined_msgs
)

local corrupt_mirror = new_mirror()
open_console(rd_corrupt, 3, 3)
drain_unlock_frames(rd_corrupt, corrupt_mirror)
assert(corrupt_mirror.nodes.root.status == "unlocked", "root imported despite bad lines")
assert(corrupt_mirror.nodes.stock_parts_t2.status == "unlocked", "stock_parts_t2 imported despite bad lines")
assert_all_balances_zero(corrupt_mirror, "points line ignored; balances stay 0")
assert(#t.script_errors() == 0, "no script errors in corrupt-line scenario")

-- ---------------------------------------------------------------
-- 6. Silicon holding a dropped RD ID card is denied `disk.save` & `disk.load`.
-- ---------------------------------------------------------------
local SILICON_DISK_WORLD = [==[(
    name: "silicon research disk refusal bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    files: {
        "valid_rd": (
            name: "research_backup",
            ext: "rd",
            body: r#"RD1
root
"#,
        ),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [(
        rows: ["#######", "#G....#", "#..o..#", "#.....#", "#######"],
        conduits: [
            (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
        structures: [
            (1, 2, "apn"),
            (2, 3, "player_spawn", { "jobs": "scientist" }),
            (4, 3, "player_spawn", { "jobs": "research_director" }),
        ],
        machines: [(4, 2, "research_core")],
        mobs: [(3, 2, "android_shell")],
        items: [
            (2, 2, "laptop"),
            (3, 2, "id_research_director"),
            (5, 3, "floppy_disk", { "file.valid_rd": true }),
        ],
    )],
    roof: [".......", ".......", ".......", ".......", "......."],
)]==]

t.world(SILICON_DISK_WORLD, 0)
local sil_sci = t.join("scientist")
local sil_rd = t.join("research_director")
t.run_seconds(2.0)

-- Seat the valid backup floppy in the core before the silicon attempts access.
t.click(sil_rd, 5, 3, assert(t.target_at(sil_rd, 5, 3, "floppy_disk")))
t.run_ticks(2)
t.click(sil_rd, 4, 2, assert(t.target_at(sil_rd, 4, 2, "research_core")))
t.run_ticks(3)
assert(t.hands(sil_rd).held == nil, "RD inserted valid backup floppy into core")

-- Scientist pilots adjacent `android_shell`, opens the core panel, then picks up
-- the dropped `id_research_director` and presses `load` and `save`.
laptop.ready(sil_sci, 2, 2)
local shell_target = assert(t.target_at(sil_sci, 3, 2, "name:android shell"), "android shell visible")
t.click(sil_sci, 3, 2, shell_target)
t.run_ticks(2)
t.use_self(sil_sci)
t.run_ticks(2)
local sil_desk = ui_controls.record(assert(t.ui(sil_sci), "laptop desktop open"))
local sil_script = if sil_desk.script then ui_controls.record(sil_desk.script) else sil_desk
local sil_app_uid: number? = nil
for _, app in ui_controls.rows(ui_controls.record(sil_script.data).apps) do
    if app.app_id == "android" then
        sil_app_uid = ui_controls.number(app.uid)
    end
end
assert(sil_app_uid ~= nil, "android.app available on laptop")
local sil_lap = assert(t.ui_document(sil_sci), "laptop scope")
t.ui_press(
    sil_sci,
    "doc/" .. tostring(sil_lap.document) .. "/" .. tostring(sil_lap.generation)
        .. "/app/" .. tostring(sil_app_uid) .. "/launch"
)
t.run_ticks(3)
assert(t.remote(sil_sci) ~= nil, "piloting android_shell")
local core_target = assert(t.remote_target_at(sil_sci, 4, 2, "research core"), "core visible to android_shell")
t.remote_click(sil_sci, 4, 2, core_target)
t.run_ticks(3)
local id_target = assert(t.remote_target_at(sil_sci, 3, 2, "research director's ID card"), "RD ID visible to android_shell")
t.remote_click(sil_sci, 3, 2, id_target)
t.run_ticks(2)
t.remote_ui_press(sil_sci, "load", nil, CORE_CHANNEL)
t.run_ticks(4)
t.remote_ui_press(sil_sci, "save", nil, CORE_CHANNEL)
t.run_ticks(4)
assert(#t.ledger_rows("unlock_granted") == 0, "silicon holding RD ID cannot load research backup disk")
assert(#t.script_errors() == 0, "no script errors in silicon disk refusal spec")
