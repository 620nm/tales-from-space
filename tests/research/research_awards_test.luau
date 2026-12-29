-- Departmental research point awards:
-- 1. Pure unit checks on `tuning.AWARDS` covering all 10 approved sources
--    (exactly 2 per department across engineering, medical, security, supply,
--    and science), positive caps, and loop thresholds.
-- 2. Live departmental earnings, per-target cap enforcement, high-frequency
--    loop threshold accumulation (reflection chamber 5 Hz), actorless blood
--    forensics, and strict currency isolation (engineering points cannot buy
--    science-only or medical-only nodes when general balance is 0).
-- 3. Unreachable / unpowered research core earns 0 points and sends the
--    no-core notice to the actor at most once per shift.
local clock = require("@helpers/clock")
local ui_controls = require("@helpers/ui_controls")

local CHANNEL = "research_console"
local PTS_GENERAL = "lunatic/tfs:research.pts.general"
local PTS_ENGINEERING = "lunatic/tfs:research.pts.engineering"
local PTS_MEDICAL = "lunatic/tfs:research.pts.medical"
local PTS_SECURITY = "lunatic/tfs:research.pts.security"
local PTS_SUPPLY = "lunatic/tfs:research.pts.supply"
local PTS_SCIENCE = "lunatic/tfs:research.pts.science"
local NO_CORE_MSG =
    "No powered research core is reachable; departmental research work earned no points."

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

local function node_of(mirror: FeedMirror, id: string): NodeMirror
    return assert(mirror.nodes[id], "missing unlock node: " .. id)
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

local function drain_unlock_frames(player: number, mirror: FeedMirror): number
    return apply_unlock_frames(mirror, t.received(player, "UnlockTreeSnapshot"))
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

local function assert_unlock_refused(player: number, node_id: string, mirror: FeedMirror): ()
    local scope = assert(t.ui_document(player, CHANNEL), "console document scope")
    local prefix = "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
    local unlock_btn = ui_controls.find(player, "/tree/unlock", scope)
    if unlock_btn ~= nil then
        local node = assert(mirror.nodes[node_id], "known unlock node: " .. node_id)
        t.ui_press(player, prefix .. "/tree/node/" .. tostring(node.display_index))
        local refreshed = assert(ui_controls.find(player, "/tree/unlock", scope), "unlock button rendered")
        assert(refreshed.disabled == true, "unaffordable node disables unlock button: " .. node_id)
    else
        local idx = script_action_index(player, "unlock")
        local base = prefix .. "/action/" .. tostring(idx)
        t.ui_edit(player, base .. "/value", node_id)
        t.ui_press(player, base .. "/send")
        t.run_seconds(0.6)
    end
end

local function press_unlock(player: number, node_id: string, mirror: FeedMirror): ()
    local scope = assert(t.ui_document(player, CHANNEL), "console document scope")
    local prefix = "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
    if ui_controls.find(player, "/tree/unlock", scope) ~= nil then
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

local function step_x(player: number, target_x: number): ()
    for _ = 1, 20 do
        local x = t.pos(player)
        if x == target_x then
            return
        end
        t.move(player, if x < target_x then "east" else "west")
        t.run_ticks(5)
    end
    local fx = t.pos(player)
    assert(fx == target_x, "expected x=" .. tostring(target_x) .. ", got " .. tostring(fx))
end

local function step_y(player: number, target_y: number): ()
    for _ = 1, 10 do
        local _, y = t.pos(player)
        if y == target_y then
            return
        end
        t.move(player, if y < target_y then "south" else "north")
        t.run_ticks(5)
    end
    local _, fy = t.pos(player)
    assert(fy == target_y, "expected y=" .. tostring(target_y) .. ", got " .. tostring(fy))
end

local function walk_corridor(player: number, target_x: number, target_y: number): ()
    step_y(player, 2)
    step_x(player, target_x)
    step_y(player, target_y)
end

local function clear_hands(player: number): ()
    if t.hands(player).held ~= nil then
        t.drop(player)
        t.run_ticks(2)
    end
    t.swap_hands(player)
    t.run_ticks(1)
    if t.hands(player).held ~= nil then
        t.drop(player)
        t.run_ticks(2)
    end
    assert(t.hands(player).held == nil, "active hand cleared")
end

local function smash_and_refit_light(player: number, lx: number): ()
    walk_corridor(player, lx, 2)
    assert(t.hands(player).held == "toolbox", "holding toolbox before shattering light")
    local light_target = assert(t.target_at(player, lx, 1, "light"), "light visible at " .. tostring(lx))
    t.click(player, lx, 1, light_target)
    t.run_ticks(2)
    assert(not assert(t.light_at(lx, 1)).enabled, "light shattered at x=" .. tostring(lx))

    t.swap_hands(player)
    t.run_ticks(1)
    assert(t.hands(player).held == "light_replacer", "holding light_replacer before refit")
    t.click(player, lx, 1, assert(t.target_at(player, lx, 1, "light")))
    t.run_ticks(3)
    assert(assert(t.light_at(lx, 1)).enabled, "light refit succeeded at x=" .. tostring(lx))

    t.swap_hands(player)
    t.run_ticks(1)
end

-- ---------------------------------------------------------------
-- 1. Pure unit checks on `tuning.AWARDS` (all 10 approved sources)
-- ---------------------------------------------------------------
local tuning_mod = ui_controls.record(t.content_module("research/tuning"))
assert(
    tuning_mod.AWARDS_NO_CORE_KEY == "lunatic/tfs:research.awards.no_core",
    "no-core award notice key matches contract"
)
local has_no_core_message = false
for _, key in ui_controls.array(tuning_mod.MESSAGE_KEYS) do
    if key == "lunatic/tfs:research.awards.no_core" then
        has_no_core_message = true
        break
    end
end
assert(has_no_core_message, "no-core award notice key registered in MESSAGE_KEYS")

local expected_sources: { [string]: string } = {
    eng_light_refit = "engineering",
    eng_phase_flush = "engineering",
    med_surgery_step = "medical",
    med_defib = "medical",
    sec_camera_restore = "security",
    sec_blood_forensics = "security",
    sup_tanker_unload = "supply",
    sup_ripley_crate_load = "supply",
    sci_reflection_heat = "science",
    sci_electrolyzer_split = "science",
}
local loop_sources: { [string]: boolean } = {
    sup_tanker_unload = true,
    sci_reflection_heat = true,
    sci_electrolyzer_split = true,
}

local award_order = ui_controls.array(tuning_mod.AWARD_ORDER)
assert(#award_order == 10, "AWARD_ORDER lists exactly 10 sources")

local awards_table = ui_controls.record(tuning_mod.AWARDS)
local dept_counts: { [string]: number } = {
    general = 0,
    engineering = 0,
    medical = 0,
    security = 0,
    supply = 0,
    science = 0,
}
local total_sources = 0
for source_id, raw_spec in awards_table do
    total_sources += 1
    local spec = ui_controls.record(raw_spec)
    local expected_dept = assert(expected_sources[source_id], "approved source id: " .. source_id)
    local dept = ui_controls.text(spec.dept)
    assert(dept == expected_dept, source_id .. " maps to department " .. expected_dept)
    dept_counts[dept] = (dept_counts[dept] or 0) + 1

    local amount = ui_controls.number(spec.amount)
    local shift_cap = ui_controls.number(spec.per_shift_cap)
    assert(amount > 0 and amount % 1 == 0, source_id .. " has positive whole amount")
    assert(shift_cap >= amount and shift_cap % 1 == 0, source_id .. " has valid per_shift_cap")
    if spec.per_target_cap ~= nil then
        local target_cap = ui_controls.number(spec.per_target_cap)
        assert(
            target_cap >= amount and target_cap <= shift_cap and target_cap % 1 == 0,
            source_id .. " has valid per_target_cap"
        )
    end
    if loop_sources[source_id] then
        local threshold = ui_controls.number(spec.threshold)
        assert(threshold > 0, source_id .. " declares positive work threshold")
    end
end

assert(total_sources == 10, "tuning.AWARDS declares exactly 10 sources")
assert(dept_counts.general == 0, "general has 0 departmental award sources")
assert(dept_counts.engineering == 2, "engineering has exactly 2 award sources")
assert(dept_counts.medical == 2, "medical has exactly 2 award sources")
assert(dept_counts.security == 2, "security has exactly 2 award sources")
assert(dept_counts.supply == 2, "supply has exactly 2 award sources")
assert(dept_counts.science == 2, "science has exactly 2 award sources")

-- ---------------------------------------------------------------
-- 2. Live departmental awards, cap enforcement, loop accumulation,
--    and cross-department currency isolation.
-- ---------------------------------------------------------------
local AWARDS_WORLD = [==[(
    name: "departmental awards bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    blends: {
        "uf6_charge": (
            rows: [("uf6:gas", 40.0)],
            temperature_k: 380.0,
            amount: total,
        ),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'l': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Light), light: Some("#FFD6AA")),
    },
    levels: [
        (
            rows: [
                "#############",
                "#G..llllllll#",
                "#..o........#",
                "#...........#",
                "#...........#",
                "#############",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "apn"),
                (2, 1, "reflection_chamber", { "blend": "uf6_charge" }),
                (3, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (6, 3, "optable"),
                (5, 3, "player_spawn", { "jobs": "research_director" }),
                (3, 4, "player_spawn", { "jobs": "scientist" }),
                (6, 3, "player_spawn", { "jobs": "assistant" }),
            ],
            machines: [
                (2, 3, "research_core"),
                (3, 3, "research_console"),
            ],
            items: [
                (5, 2, "toolbox"),
                (6, 2, "light_replacer"),
                (5, 4, "scalpel"),
                (6, 4, "cautery"),
            ],
            links: [(3, 1, 2, 3), (3, 1, 3, 3)],
        ),
    ],
    roof: [
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
    ],
)]==]

t.world(AWARDS_WORLD, 0)
local rd = t.join("research_director")
local sci = t.join("scientist")
local assistant = t.join("assistant")
local _ = t.received(rd)
local _ = t.received(sci)
t.run_seconds(1.0)

-- Scientist keeps a live mirror on the console throughout the shift.
local sci_mirror = new_mirror()
open_console(sci, 3, 3)
assert(drain_unlock_frames(sci, sci_mirror) >= 1, "scientist receives live unlock feed")
assert(sci_mirror.balances[PTS_GENERAL] == 0, "general pool starts at 0")
assert(sci_mirror.balances[PTS_ENGINEERING] == 0, "engineering pool starts at 0")
assert(sci_mirror.balances[PTS_MEDICAL] == 0, "medical pool starts at 0")
assert(sci_mirror.balances[PTS_SECURITY] == 0, "security pool starts at 0")
assert(sci_mirror.balances[PTS_SUPPLY] == 0, "supply pool starts at 0")
assert(sci_mirror.balances[PTS_SCIENCE] == 0, "science pool starts at 0")

-- Pick up toolbox (active hand) and light_replacer (off-hand).
walk_corridor(rd, 5, 2)
t.click(rd, 5, 2, assert(t.target_at(rd, 5, 2, "toolbox")))
t.run_ticks(2)
assert(t.hands(rd).held == "toolbox", "RD picks up toolbox")
t.swap_hands(rd)
t.run_ticks(1)
walk_corridor(rd, 6, 2)
t.click(rd, 6, 2, assert(t.target_at(rd, 6, 2, "light_replacer")))
t.run_ticks(2)
assert(t.hands(rd).held == "light_replacer", "RD picks up light_replacer")
t.swap_hands(rd)
t.run_ticks(1)

-- Light refit #1 awards +10 engineering points.
local dep_before = #t.ledger_rows("unlock_deposited")
smash_and_refit_light(rd, 4)
drain_unlock_frames(sci, sci_mirror)
assert(#t.ledger_rows("unlock_deposited") == dep_before + 1, "light refit records 1 deposit")
assert(sci_mirror.balances[PTS_ENGINEERING] == 10, "first light refit grants 10 engineering pts")

-- Repeating the same light fixture hits per_target_cap (10) and grants 0 more.
local dep_repeat_before = #t.ledger_rows("unlock_deposited")
smash_and_refit_light(rd, 4)
drain_unlock_frames(sci, sci_mirror)
assert(
    #t.ledger_rows("unlock_deposited") == dep_repeat_before,
    "repeating a capped light refit emits 0 new deposits"
)
assert(sci_mirror.balances[PTS_ENGINEERING] == 10, "capped light refit grants 0 additional pts")

-- Refit three more distinct lights to reach 40 engineering (matching root cost).
smash_and_refit_light(rd, 5)
smash_and_refit_light(rd, 6)
smash_and_refit_light(rd, 7)
drain_unlock_frames(sci, sci_mirror)
assert(sci_mirror.balances[PTS_ENGINEERING] == 40, "four distinct light refits earn 40 engineering pts")
assert(sci_mirror.balances[PTS_GENERAL] == 0 and sci_mirror.balances[PTS_SCIENCE] == 0, "general and science remain 0")

-- Engineering points (40) CANNOT buy science-only `root` (cost 40 sci/gen) when general == 0.
walk_corridor(rd, 5, 2)
clear_hands(rd)
walk_corridor(rd, 4, 3)
local rd_mirror = new_mirror()
open_console(rd, 3, 3)
assert(drain_unlock_frames(rd, rd_mirror) >= 1, "RD receives live unlock feed")
assert(rd_mirror.balances[PTS_ENGINEERING] == 40, "RD sees 40 engineering pts")
assert(node_of(rd_mirror, "root").affordable == false, "root is NOT affordable with only engineering pts")
assert_unlock_refused(rd, "root", rd_mirror)
drain_unlock_frames(rd, rd_mirror)
assert(#t.ledger_rows("unlock_acquired") == 0, "engineering pts cannot unlock science-only root")
assert(rd_mirror.balances[PTS_ENGINEERING] == 40, "engineering pts remain unspent")
t.ui_close(rd, CHANNEL)
t.run_ticks(2)

-- Science 5 Hz reflection chamber accumulates joules into whole 200 kJ chunks
-- (zero deposit before first threshold, bounded deposits after 5+ seconds).
walk_corridor(rd, 2, 2)
local sci_dep_before = #t.ledger_rows("unlock_deposited")
t.click(rd, 2, 1, assert(t.target_at(rd, 2, 1, "reflection_chamber")))
t.run_ticks(2)
ui_controls.script_action(rd, "toggle_power")
t.run_ticks(2)

t.run_seconds(0.4)
drain_unlock_frames(sci, sci_mirror)
assert(
    #t.ledger_rows("unlock_deposited") == sci_dep_before,
    "reflection chamber emits 0 deposits before crossing 200 kJ threshold"
)
assert(sci_mirror.balances[PTS_SCIENCE] == 0, "science balance stays 0 before threshold")

t.run_seconds(5.2)
drain_unlock_frames(sci, sci_mirror)
local sci_dep_delta = #t.ledger_rows("unlock_deposited") - sci_dep_before
assert(
    sci_dep_delta >= 4 and sci_dep_delta <= 7,
    "reflection chamber emits bounded threshold chunks (got " .. tostring(sci_dep_delta) .. ")"
)
assert(
    sci_mirror.balances[PTS_SCIENCE] >= 40,
    "reflection chamber earned >= 40 science pts, got " .. tostring(sci_mirror.balances[PTS_SCIENCE])
)

-- Disengage chamber so temperature stays bounded, then unlock `root` with earned science pts.
ui_controls.script_action(rd, "toggle_power")
t.run_ticks(2)
walk_corridor(rd, 4, 3)
open_console(rd, 3, 3)
drain_unlock_frames(rd, rd_mirror)
assert(node_of(rd_mirror, "root").affordable == true, "root is now affordable from earned science pts")
press_unlock(rd, "root", rd_mirror)
drain_unlock_frames(rd, rd_mirror)
assert(node_of(rd_mirror, "root").status == "unlocked", "RD unlocks root with earned science pts")
assert(#t.ledger_rows("unlock_acquired") == 1, "root unlock recorded")
t.ui_close(rd, CHANNEL)
t.run_ticks(2)

-- Refit four more distinct lights (x = 8..11) to earn 80 engineering pts total.
walk_corridor(rd, 5, 2)
t.click(rd, 5, 2, assert(t.target_at(rd, 5, 2, "toolbox")))
t.run_ticks(2)
t.swap_hands(rd)
t.run_ticks(1)
t.click(rd, 5, 2, assert(t.target_at(rd, 5, 2, "light_replacer")))
t.run_ticks(2)
t.swap_hands(rd)
t.run_ticks(1)
smash_and_refit_light(rd, 8)
smash_and_refit_light(rd, 9)
smash_and_refit_light(rd, 10)
smash_and_refit_light(rd, 11)
drain_unlock_frames(sci, sci_mirror)
assert(sci_mirror.balances[PTS_ENGINEERING] == 80, "eight distinct light refits earn 80 engineering pts")

-- Engineering points (80) afford `stock_parts_t2` (eng) but CANNOT buy
-- medical-only `server_cooling` (cost 80 med/gen) when general == 0.
walk_corridor(rd, 5, 2)
clear_hands(rd)
walk_corridor(rd, 4, 3)
open_console(rd, 3, 3)
drain_unlock_frames(rd, rd_mirror)
assert(rd_mirror.balances[PTS_ENGINEERING] == 80, "RD sees 80 engineering pts")
assert(rd_mirror.balances[PTS_MEDICAL] == 0 and rd_mirror.balances[PTS_GENERAL] == 0, "medical and general are 0")
assert(node_of(rd_mirror, "stock_parts_t2").affordable == true, "engineering pts afford stock_parts_t2")
assert(node_of(rd_mirror, "server_cooling").affordable == false, "engineering pts CANNOT afford medical-only server_cooling")
assert_unlock_refused(rd, "server_cooling", rd_mirror)
drain_unlock_frames(rd, rd_mirror)
assert(#t.ledger_rows("unlock_acquired") == 1, "engineering pts cannot unlock medical-only server_cooling")
assert(rd_mirror.balances[PTS_ENGINEERING] == 80, "engineering pts stay 80 after refused medical unlock")
t.ui_close(rd, CHANNEL)
t.run_ticks(2)

-- Medical surgery step awards +10 per distinct (patient, op) and caps repeats.
t.rest(assistant, true)
t.unequip(assistant, "uniform")
t.run_ticks(2)
t.set_zone(rd, "chest")

walk_corridor(rd, 5, 4)
t.click(rd, 5, 4, assert(t.target_at(rd, 5, 4, "scalpel")))
t.run_ticks(2)
assert(t.hands(rd).held == "scalpel", "RD holds scalpel")
t.swap_hands(rd)
t.run_ticks(1)
step_x(rd, 6)
t.click(rd, 6, 4, assert(t.target_at(rd, 6, 4, "cautery")))
t.run_ticks(2)
assert(t.hands(rd).held == "cautery", "RD holds cautery in second hand")
t.swap_hands(rd)
t.run_ticks(1)
step_x(rd, 5)
step_y(rd, 3)

t.click(rd, 6, 3, t.body_target(rd, assistant))
t.run_ticks(clock.deadline_ticks(1.6) + 5)
drain_unlock_frames(sci, sci_mirror)
assert(sci_mirror.balances[PTS_MEDICAL] == 10, "incise_skin surgery step earns 10 medical pts")

t.swap_hands(rd)
t.run_ticks(1)
t.click(rd, 6, 3, t.body_target(rd, assistant))
t.run_ticks(clock.deadline_ticks(2.4) + 5)
drain_unlock_frames(sci, sci_mirror)
assert(sci_mirror.balances[PTS_MEDICAL] == 20, "close_incision surgery step earns 10 more medical pts")

-- Repeating incise_skin on the same patient hits per-patient/per-op cap (10).
t.swap_hands(rd)
t.run_ticks(1)
local med_dep_before = #t.ledger_rows("unlock_deposited")
t.click(rd, 6, 3, t.body_target(rd, assistant))
t.run_ticks(clock.deadline_ticks(1.6) + 5)
drain_unlock_frames(sci, sci_mirror)
assert(#t.ledger_rows("unlock_deposited") == med_dep_before, "repeated surgery op on same patient emits 0 deposits")
assert(sci_mirror.balances[PTS_MEDICAL] == 20, "repeated surgery op grants 0 extra medical pts")

-- Actorless security deck blood forensics earns +15 once per victim,
-- even across distinct tiles/blood decals.
t.rest(assistant, false)
t.run_ticks(2)
step_y(rd, 4)
clear_hands(rd)
walk_corridor(rd, 5, 2)
t.click(rd, 5, 2, assert(t.target_at(rd, 5, 2, "toolbox")))
t.run_ticks(2)
step_y(rd, 3)
t.click(rd, 6, 3, t.body_target(rd, assistant))
t.run_ticks(10)
drain_unlock_frames(sci, sci_mirror)
assert(sci_mirror.balances[PTS_SECURITY] == 15, "deck blood forensics awards 15 security pts")

-- Move victim onto a fresh clean tile so a brand-new blood decal is logged,
-- proving the per-victim award cap blocks repeat farming.
t.move(assistant, "east")
t.run_ticks(6)
walk_corridor(rd, 7, 2)
local sec_dep_before = #t.ledger_rows("unlock_deposited")
t.click(rd, 7, 3, t.body_target(rd, assistant))
t.run_ticks(10)
drain_unlock_frames(sci, sci_mirror)
assert(#t.ledger_rows("unlock_deposited") == sec_dep_before, "repeat blood forensics on same victim is capped")
assert(sci_mirror.balances[PTS_SECURITY] == 15, "repeat blood forensics grants 0 extra security pts")
assert(#t.script_errors() == 0, "no script errors in live departmental awards spec")

-- ---------------------------------------------------------------
-- 3. Unreachable / unpowered research core earns 0 points and
--    tells the actor at most once per shift.
-- ---------------------------------------------------------------
local NO_CORE_WORLD = [==[(
    name: "unpowered core award bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'l': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Light), light: Some("#FFD6AA")),
    },
    levels: [
        (
            rows: [
                "#######",
                "#G.ll.#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "apn"),
                (3, 2, "player_spawn", { "jobs": "engineer" }),
            ],
            machines: [
                (5, 3, "research_core"),
            ],
            items: [
                (3, 2, "toolbox"),
                (4, 2, "light_replacer"),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]

t.world(NO_CORE_WORLD, 0)
local eng = t.join("engineer")
t.run_seconds(0.6)
local _ = t.messages(eng)

t.click(eng, 3, 2, assert(t.target_at(eng, 3, 2, "toolbox")))
t.run_ticks(2)
t.swap_hands(eng)
t.run_ticks(1)
t.click(eng, 4, 2, assert(t.target_at(eng, 4, 2, "light_replacer")))
t.run_ticks(2)
t.swap_hands(eng)
t.run_ticks(1)

local function count_no_core_notices(player: number): number
    local hits = 0
    for _, msg in t.messages(player) do
        if msg == NO_CORE_MSG then
            hits += 1
        end
    end
    return hits
end

-- First light refit with only an unpowered core: 0 deposits, 1 notice.
smash_and_refit_light(eng, 3)
assert(#t.ledger_rows("unlock_deposited") == 0, "unpowered core earns 0 points on first refit")
assert(count_no_core_notices(eng) == 1, "actor is told once when no powered core is reachable")

-- Second light refit on another light: still 0 deposits, 0 repeat notices.
smash_and_refit_light(eng, 4)
assert(#t.ledger_rows("unlock_deposited") == 0, "unpowered core earns 0 points on second refit")
assert(count_no_core_notices(eng) == 0, "actor is NOT spammed with repeat no-core notices")
assert(#t.script_errors() == 0, "no script errors in unreachable-core awards spec")
