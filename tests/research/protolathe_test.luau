-- Research protolathe:
-- unit checks for the 20 stock-part design catalog and grant words,
-- standalone basic Tier 1 printing with no research core on the network,
-- core-linked Tier 2 unlock + print + network cut refusal (with basic still working),
-- clean power-loss abort and queue cancellation with no unpowered spawns,
-- and in-flight print completion after the player walks away and after core cut
-- while queued locked Tier 2+ designs are refused cleanly.
local power = require("@helpers/power")
local ui_controls = require("@helpers/ui_controls")

local CONSOLE_CHANNEL = "research_console"
local LATHE_CHANNEL = "protolathe"

type NodeMirror = {
    display_index: number,
    id: string,
    status: string,
}

type FeedMirror = {
    nodes: { [string]: NodeMirror },
    node_by_index: { [number]: NodeMirror },
}

local function new_mirror(): FeedMirror
    return {
        nodes = {},
        node_by_index = {},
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
                table.clear(mirror.nodes)
                table.clear(mirror.node_by_index)
                local snap = ui_controls.record(frame.value)
                for _, node in ui_controls.rows(snap.nodes) do
                    local idx = ui_controls.number(node.display_index)
                    local nid = ui_controls.text(node.id)
                    local entry: NodeMirror = {
                        display_index = idx,
                        id = nid,
                        status = ui_controls.text(node.status),
                    }
                    mirror.node_by_index[idx] = entry
                    mirror.nodes[nid] = entry
                end
            elseif op == "set" then
                local delta = ui_controls.record(frame.value)
                if delta.nodes ~= nil then
                    for _, node in ui_controls.rows(delta.nodes) do
                        local entry = mirror.node_by_index[ui_controls.number(node.display_index)]
                        if entry ~= nil then
                            entry.status = ui_controls.text(node.status)
                        end
                    end
                end
            end
        end
    end
    return count
end

local function count_items(x: number, y: number, item_id: string): number
    local total = 0
    for _, id in t.items_at(x, y) do
        if id == item_id then
            total += 1
        end
    end
    return total
end

local function has_overlay(player: number, target: SpecObservedTarget, layer: string): boolean
    return table.find(t.layers(player, target), layer) ~= nil
end

local function lathe_data(player: number, tag: string?): ui_controls.Record
    local panel = ui_controls.record(
        assert(t.ui(player, LATHE_CHANNEL), "protolathe window open: " .. (tag or "?"))
    )
    assert(panel.document == "script", "protolathe is a script document")
    return ui_controls.record(panel.data)
end

local function open_lathe(player: number, x: number, y: number): ()
    assert(t.hands(player).held == nil, "empty hand opens protolathe")
    local target = assert(t.target_at(player, x, y, "protolathe"), "protolathe visible")
    t.click(player, x, y, target)
    t.run_ticks(4)
end

local function open_console(player: number, x: number, y: number): ()
    assert(t.hands(player).held == nil, "empty hand opens research console")
    local target = assert(t.target_at(player, x, y, "research_console"), "research console visible")
    t.click(player, x, y, target)
    t.run_ticks(4)
end

local function press_lathe_print(player: number, design_id: string): ()
    local scope = assert(t.ui_document(player, LATHE_CHANNEL), "protolathe document scope")
    local btn = assert(
        ui_controls.find(player, "/print/" .. design_id, scope),
        "print button rendered for " .. design_id
    )
    assert(btn.disabled ~= true, "print button enabled for " .. design_id)
    t.ui_press(player, btn.id)
    t.run_ticks(2)
end

local function press_lathe_sync(player: number): ()
    local scope = assert(t.ui_document(player, LATHE_CHANNEL), "protolathe document scope")
    local btn = assert(ui_controls.find(player, "/sync", scope), "sync button rendered")
    t.ui_press(player, btn.id)
    t.run_seconds(0.4)
end

local function press_lathe_clear_queue(player: number): ()
    local scope = assert(t.ui_document(player, LATHE_CHANNEL), "protolathe document scope")
    local btn = assert(ui_controls.find(player, "/queue/clear", scope), "clear queue button rendered")
    t.ui_press(player, btn.id)
    t.run_ticks(2)
end

local function press_console_unlock(player: number, node_id: string, mirror: FeedMirror): ()
    local scope = assert(t.ui_document(player, CONSOLE_CHANNEL), "console document scope")
    local prefix = "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
    local node = assert(mirror.nodes[node_id], "known unlock node: " .. node_id)
    t.ui_press(player, prefix .. "/tree/node/" .. tostring(node.display_index))
    t.ui_press(player, prefix .. "/tree/unlock")
    t.run_seconds(0.6)
end

local function has_design(data: ui_controls.Record, design_id: string): boolean
    for _, row in ui_controls.rows(data.designs) do
        if row.id == design_id then
            return true
        end
    end
    return false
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

local function walk(player: number, steps: { "north" | "south" | "east" | "west" }): ()
    for _, dir in steps do
        t.move(player, dir)
        t.run_ticks(6)
    end
end

-- ---------------------------------------------------------------
-- 0. Pure design catalog unit checks
-- ---------------------------------------------------------------
local designs_mod = ui_controls.record(t.content_module("research/designs"))
local tuning_mod = ui_controls.record(t.content_module("research/tuning"))

local order_list = ui_controls.array(designs_mod.ORDER)
assert(#order_list == 20, "catalog declares all 20 stock parts (5 kinds x 4 tiers)")

local by_id = ui_controls.record(designs_mod.BY_ID)
local tier1_ids = { "capacitor", "matter_bin", "micro_laser", "scanning_module", "servo" }
for _, id in tier1_ids do
    local t1 = ui_controls.record(by_id[id])
    assert(t1.item == id and t1.requires_word == nil, "tier 1 basic part requires no word: " .. id)
    local t2 = ui_controls.record(by_id[id .. ".tier2"])
    assert(t2.item == id .. ".tier2" and t2.requires_word == "stock_tier2", "tier 2 requires stock_tier2")
    local t3 = ui_controls.record(by_id[id .. ".tier3"])
    assert(t3.item == id .. ".tier3" and t3.requires_word == "stock_tier3", "tier 3 requires stock_tier3")
    local t4 = ui_controls.record(by_id[id .. ".tier4"])
    assert(t4.item == id .. ".tier4" and t4.requires_word == "stock_tier4", "tier 4 requires stock_tier4")
end

local grant_words: { [string]: boolean } = {}
for _, node in ui_controls.rows(tuning_mod.NODES) do
    for _, word in ui_controls.array(node.grants) do
        grant_words[ui_controls.text(word)] = true
    end
end
assert(grant_words.stock_tier2, "tuning tree grants stock_tier2")
assert(grant_words.stock_tier3, "tuning tree grants stock_tier3")
assert(grant_words.stock_tier4, "tuning tree grants stock_tier4")

-- ---------------------------------------------------------------
-- 1. Basic (Tier 1) print with NO core on the network
-- ---------------------------------------------------------------
local STANDALONE_WORLD = [==[(
    name: "protolathe standalone bench",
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
            ],
            structures: [
                (1, 2, "apc"),
                (4, 3, "player_spawn", { "jobs": "assistant" }),
            ],
            machines: [
                (4, 2, "protolathe"),
            ],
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

t.world(STANDALONE_WORLD, 0)
local crew = t.join("assistant")
t.run_seconds(1.0)

local standalone_target = assert(t.target_at(crew, 4, 2, "protolathe"), "standalone protolathe visible")
open_lathe(crew, 4, 2)
local s1 = lathe_data(crew, "standalone_open")
assert(s1.powered == true, "standalone protolathe is powered")
assert(s1.connected == false, "standalone protolathe sees no core")
assert(#ui_controls.rows(s1.designs) == 5, "only 5 basic Tier 1 designs are offered without a core")
assert(has_design(s1, "capacitor"), "basic capacitor is offered standalone")
assert(not has_design(s1, "capacitor.tier2"), "tier 2 capacitor is hidden without a core")

local s1_scope = assert(t.ui_document(crew, LATHE_CHANNEL), "standalone scope")
assert(ui_controls.find(crew, "/print/capacitor.tier2", s1_scope) == nil, "no tier 2 print button standalone")

press_lathe_print(crew, "capacitor")
t.run_seconds(0.5)
local s1_mid = lathe_data(crew, "standalone_mid")
assert(s1_mid.printing == true, "protolathe reports active printing")
assert(#ui_controls.rows(s1_mid.queue) == 1, "active print sits in queue readout")
assert(has_overlay(crew, standalone_target, "protolathe_n"), "working overlay protolathe_n active while printing")
assert(count_items(4, 2, "capacitor") == 0, "capacitor has not dropped before print duration completes")

t.run_seconds(3.0)
assert(count_items(4, 2, "capacitor") == 1, "basic capacitor drops onto protolathe tile")
local s1_done = lathe_data(crew, "standalone_done")
assert(s1_done.printing == false, "protolathe returns to idle after print")
assert(#ui_controls.rows(s1_done.queue) == 0, "queue is empty after print completes")
assert(not has_overlay(crew, standalone_target, "protolathe_n"), "working overlay clears when idle")
assert(#t.script_errors() == 0, "no script errors in standalone bench")

-- ---------------------------------------------------------------
-- 2. Unlock Tier 2 on core -> print Tier 2 -> cut network ->
--    Tier 2 refused again while basic still works
-- ---------------------------------------------------------------
local LAB_WORLD = [==[(
    name: "protolathe research lab bench",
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
                "##########",
                "#G.......#",
                "#...o....#",
                "#........#",
                "#........#",
                "##########",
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
                (1, 2, "apc"),
                (4, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (4, 3, "player_spawn", { "jobs": "research_director" }),
            ],
            machines: [
                (2, 2, "research_core"),
                (3, 2, "research_console"),
                (5, 2, "protolathe"),
            ],
            links: [(4, 1, 2, 2), (4, 1, 3, 2), (4, 1, 5, 2)],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
    ],
)]==]

t.world(LAB_WORLD, 0)
local rd = t.join("research_director")
local _ = t.received(rd)
t.run_seconds(1.0)

local core_id = core_entity_id(rd, 2, 2)
deposit_points(rd, core_id, { general = 200 })

open_lathe(rd, 5, 2)
local l2_before = lathe_data(rd, "lab_before_unlock")
assert(l2_before.connected == true, "protolathe connects to core over device network")
assert(#ui_controls.rows(l2_before.designs) == 5, "only basic set offered before unlocking Tier 2")
assert(not has_design(l2_before, "capacitor.tier2"), "Tier 2 locked before research")

local rd_mirror = new_mirror()
open_console(rd, 3, 2)
assert(drain_unlock_frames(rd, rd_mirror) >= 1, "console streams station unlock tree")
press_console_unlock(rd, "root", rd_mirror)
drain_unlock_frames(rd, rd_mirror)
press_console_unlock(rd, "stock_parts_t2", rd_mirror)
drain_unlock_frames(rd, rd_mirror)
assert(rd_mirror.nodes.stock_parts_t2.status == "unlocked", "Tier 2 stock parts unlocked on core")

press_lathe_sync(rd)
local l2_after = lathe_data(rd, "lab_after_unlock")
assert(l2_after.connected == true and l2_after.synced == true, "protolathe synced unlocked words from core")
assert(#ui_controls.rows(l2_after.designs) == 10, "5 Tier 1 + 5 Tier 2 designs offered after unlock")
assert(has_design(l2_after, "capacitor.tier2"), "Tier 2 capacitor unlocked on protolathe")

-- Verify category filter tab switches between Tier 2 only and All.
local l2_scope = assert(t.ui_document(rd, LATHE_CHANNEL), "lab lathe scope")
local t2_tab = assert(ui_controls.find(rd, "/category/stock_tier2", l2_scope), "Tier 2 category button rendered")
t.ui_press(rd, t2_tab.id)
assert(ui_controls.find(rd, "/print/capacitor.tier2", l2_scope) ~= nil, "Tier 2 filter shows capacitor.tier2")
assert(ui_controls.find(rd, "/print/capacitor", l2_scope) == nil, "Tier 2 filter hides basic capacitor")
local all_tab = assert(ui_controls.find(rd, "/category/all", l2_scope), "All category button rendered")
t.ui_press(rd, all_tab.id)

-- Print Tier 2 capacitor and verify it drops onto the lathe tile.
press_lathe_print(rd, "capacitor.tier2")
t.run_seconds(4.5)
assert(count_items(5, 2, "capacitor.tier2") == 1, "advanced capacitor drops onto protolathe tile")

-- Cut the device network by destroying the access point; the lathe drops
-- Tier 2+ designs and refuses sync, while basic Tier 1 still prints.
local ap2 = assert(t.structure_at(4, 1), "access point present").entity
assert(t.destroy(ap2) == nil, "access point destroyed to sever network")
t.run_seconds(0.5)

local l2_cut = lathe_data(rd, "lab_after_cut")
assert(l2_cut.connected == false, "protolathe loses core connection after network cut")
assert(#ui_controls.rows(l2_cut.designs) == 5, "only basic Tier 1 set offered after network cut")
assert(not has_design(l2_cut, "capacitor.tier2"), "Tier 2 capacitor withdrawn after network cut")
assert(
    ui_controls.find(rd, "/print/capacitor.tier2", l2_scope) == nil,
    "Tier 2 print button removed from UI after network cut"
)

press_lathe_sync(rd)
local l2_sync_cut = lathe_data(rd, "lab_sync_after_cut")
assert(l2_sync_cut.connected == false, "sync stays offline after network cut")
assert(
    l2_sync_cut.refusal == "lunatic/tfs:research.lathe.refusal.no_network"
        or l2_sync_cut.refusal == "lunatic/tfs:research.lathe.refusal.no_core",
    "sync after network cut reports offline refusal"
)
assert(count_items(5, 2, "capacitor.tier2") == 1, "no second Tier 2 capacitor spawned after cut")

press_lathe_print(rd, "servo")
t.run_seconds(3.5)
assert(count_items(5, 2, "servo") == 1, "basic Tier 1 servo still prints after network cut")
assert(#t.script_errors() == 0, "no script errors in unlock/cut bench")

-- ---------------------------------------------------------------
-- 3. Power loss stops printing cleanly (no unpowered spawn) +
--    queue cancel + recovery when power returns
-- ---------------------------------------------------------------
t.world(STANDALONE_WORLD, 0)
local eng = t.join("assistant")
t.run_seconds(1.0)

local pwr_target = assert(t.target_at(eng, 4, 2, "protolathe"), "power-bench protolathe visible")
open_lathe(eng, 4, 2)

-- Cancel mid-print clears active job and spawns nothing.
press_lathe_print(eng, "matter_bin")
t.run_seconds(0.5)
assert(lathe_data(eng, "cancel_mid").printing == true, "matter_bin printing before cancel")
assert(has_overlay(eng, pwr_target, "protolathe_n"), "working overlay active before cancel")
press_lathe_clear_queue(eng)
assert(lathe_data(eng, "cancel_done").printing == false, "clear queue stops active print")
assert(not has_overlay(eng, pwr_target, "protolathe_n"), "working overlay clears on cancel")
t.run_seconds(3.5)
assert(count_items(4, 2, "matter_bin") == 0, "canceled print never spawns item")

-- Cut power mid-print: stops immediately, drops overlay, never spawns while dark.
press_lathe_print(eng, "capacitor")
t.run_seconds(0.25)
assert(lathe_data(eng, "power_mid").printing == true, "capacitor printing before power loss")
assert(has_overlay(eng, pwr_target, "protolathe_n"), "working overlay active before power loss")

power.cut({ { 1, 1 } }, { { 1, 2 } })
local pwr_off = lathe_data(eng, "power_lost")
assert(pwr_off.powered == false, "protolathe reports unpowered after mains cut")
assert(pwr_off.printing == false, "power loss stops active print cleanly")
assert(#ui_controls.rows(pwr_off.queue) == 0, "power loss clears halted queue")
assert(
    pwr_off.notice == "lunatic/tfs:research.lathe.refusal.power_lost",
    "power loss records power_lost notice"
)
assert(not has_overlay(eng, pwr_target, "protolathe_n"), "working overlay clears on power loss")

local off_scope = assert(t.ui_document(eng, LATHE_CHANNEL), "unpowered scope")
local off_btn = assert(ui_controls.find(eng, "/print/capacitor", off_scope), "print button shown disabled")
assert(off_btn.disabled == true, "print button disabled while unpowered")

-- Wait well past print duration while dark: nothing spawns.
t.run_seconds(4.0)
assert(count_items(4, 2, "capacitor") == 0, "no free item spawned while unpowered")

-- Restore power: no ghost spawn from power returning, and fresh print succeeds.
t.staff_edit({
    Spawn = {
        kind = "structure",
        prototype = "generator",
        pos = { x = 1, y = 1, z = 0 },
    },
})
-- `power.cut` drained the APC cell to 0; restore it so equipment re-energizes.
t.set_store_charge(1, 2, 1.0)
power.pass()
t.run_seconds(6.0)
assert(count_items(4, 2, "capacitor") == 0, "restoring power does not spawn aborted job")
assert(lathe_data(eng, "power_back").powered == true, "protolathe regains power")

press_lathe_print(eng, "capacitor")
t.run_seconds(3.5)
assert(count_items(4, 2, "capacitor") == 1, "fresh print succeeds cleanly after power returns")
assert(#t.script_errors() == 0, "no script errors in power-loss bench")

-- ---------------------------------------------------------------
-- 4. In-flight print finishes after player walks away AND after
--    core is cut (while queued Tier 2+ designs are refused cleanly)
-- ---------------------------------------------------------------
t.world(LAB_WORLD, 0)
local rd4 = t.join("research_director")
local _ = t.received(rd4)
t.run_seconds(1.0)

local core4 = core_entity_id(rd4, 2, 2)
deposit_points(rd4, core4, { general = 200 })

local mirror4 = new_mirror()
open_console(rd4, 3, 2)
assert(drain_unlock_frames(rd4, mirror4) >= 1, "console streams unlock tree for walk-away bench")
press_console_unlock(rd4, "root", mirror4)
drain_unlock_frames(rd4, mirror4)
press_console_unlock(rd4, "stock_parts_t2", mirror4)
drain_unlock_frames(rd4, mirror4)
t.ui_close(rd4, CONSOLE_CHANNEL)
t.run_ticks(2)

open_lathe(rd4, 5, 2)
press_lathe_sync(rd4)
assert(#ui_controls.rows(lathe_data(rd4, "walk_ready").designs) == 10, "Tier 2 synced before walk-away")

-- 4a. Start Tier 2 print, walk strictly out of reach, wait: in-flight item drops.
press_lathe_print(rd4, "matter_bin.tier2")
t.run_seconds(0.25)
walk(rd4, { "east", "east", "east", "east" })
local far_x, far_y = t.pos(rd4)
assert(far_x == 8 and far_y == 3, "player walked out of reach to (8, 3)")
t.run_seconds(4.5)
assert(
    count_items(5, 2, "matter_bin.tier2") == 1,
    "in-flight Tier 2 print finishes cleanly after player walks away"
)

-- 4b. Walk back, queue in-flight Tier 2 + queued Tier 2 + queued Tier 1,
--     then cut core network AND walk away: in-flight Tier 2 and queued basic
--     Tier 1 finish, while queued Tier 2 is refused cleanly and never spawns.
walk(rd4, { "west", "west", "west", "west" })
open_lathe(rd4, 5, 2)
press_lathe_print(rd4, "capacitor.tier2")
press_lathe_print(rd4, "servo.tier2")
press_lathe_print(rd4, "micro_laser")
local q4 = lathe_data(rd4, "queued_three")
assert(q4.printing == true and #ui_controls.rows(q4.queue) == 3, "three jobs queued (1 active + 2 waiting)")

local ap4 = assert(t.structure_at(4, 1), "access point present for mid-print cut").entity
assert(t.destroy(ap4) == nil, "cut research core network mid-print")
walk(rd4, { "east", "east", "east", "east" })
t.run_seconds(9.5)

assert(
    count_items(5, 2, "capacitor.tier2") == 1,
    "already-printing Tier 2 item finishes even after core cut and player walk-away"
)
assert(
    count_items(5, 2, "servo.tier2") == 0,
    "queued Tier 2 item is refused cleanly after core cut and never spawns"
)
assert(
    count_items(5, 2, "micro_laser") == 1,
    "queued basic Tier 1 item still prints cleanly after core cut"
)
assert(#t.script_errors() == 0, "no script errors in walk-away / mid-print cut bench")
