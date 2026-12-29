-- Station AI unlock tree (`lunatic/tfs:research.ai`), server rack `research.rack`
-- share tampering & cross-network refusal, no-AI 100% station routing, RD
-- inspector perspective (zero balances/costs/affordable, non-RD refused),
-- Mind persistence across `"ghost"` observe round-trip, hidden tree silence
-- (`lunatic/tfs:research.ai_hidden`), and `apn` host parity.
local ui_controls = require("@helpers/ui_controls")

local AI_CHANNEL = "station_ai"
local CONSOLE_CHANNEL = "research_console"
local GHOST_CHANNEL = "ghost"
local AI_TREE_ID = "lunatic/tfs:research.ai"
local AI_HIDDEN_TREE_ID = "lunatic/tfs:research.ai_hidden"
local PTS_AI = "lunatic/tfs:research.pts.ai"
local PTS_GENERAL = "lunatic/tfs:research.pts.general"

type NodeMirror = {
    display_index: number,
    id: string,
    status: string,
    rank: number,
    max_rank: number,
    affordable: boolean?,
    cost_count: number,
}

type FeedMirror = {
    active: boolean,
    replaces: number,
    sets: number,
    clears: number,
    tree_id: string?,
    show_affordable: boolean?,
    currency_count: number,
    ever_saw_currency: boolean,
    ever_saw_cost: boolean,
    ever_saw_affordable: boolean,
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
        show_affordable = nil,
        currency_count = 0,
        ever_saw_currency = false,
        ever_saw_cost = false,
        ever_saw_affordable = false,
        currency_by_index = {},
        balances = {},
        node_by_index = {},
        nodes = {},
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
                local snap = ui_controls.record(frame.value)
                mirror.tree_id = ui_controls.text(snap.tree_id)
                mirror.show_affordable = snap.show_affordable == true
                local cur_rows = ui_controls.rows(snap.currencies)
                mirror.currency_count = #cur_rows
                if #cur_rows > 0 then
                    mirror.ever_saw_currency = true
                end
                for _, cur in cur_rows do
                    local idx = ui_controls.number(cur.index)
                    local cid = ui_controls.text(cur.id)
                    mirror.currency_by_index[idx] = cid
                    mirror.balances[cid] = ui_controls.number(cur.balance)
                end
                for _, node in ui_controls.rows(snap.nodes) do
                    local idx = ui_controls.number(node.display_index)
                    local nid = ui_controls.text(node.id)
                    local costs = if node.costs ~= nil then #ui_controls.rows(node.costs) else 0
                    if costs > 0 then
                        mirror.ever_saw_cost = true
                    end
                    local aff: boolean? = nil
                    if type(node.affordable) == "boolean" then
                        aff = node.affordable :: boolean
                        mirror.ever_saw_affordable = true
                    end
                    local entry: NodeMirror = {
                        display_index = idx,
                        id = nid,
                        status = ui_controls.text(node.status),
                        rank = ui_controls.number(node.rank),
                        max_rank = ui_controls.number(node.max_rank),
                        affordable = aff,
                        cost_count = costs,
                    }
                    mirror.node_by_index[idx] = entry
                    mirror.nodes[nid] = entry
                end
            elseif op == "set" then
                mirror.sets += 1
                local payload = ui_controls.record(frame.value)
                local delta = if payload.value ~= nil
                    then ui_controls.record(payload.value)
                    else payload
                if delta.currencies ~= nil then
                    for _, cur in ui_controls.rows(delta.currencies) do
                        mirror.ever_saw_currency = true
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
                            if type(node.affordable) == "boolean" then
                                entry.affordable = node.affordable :: boolean
                                mirror.ever_saw_affordable = true
                            else
                                entry.affordable = nil
                            end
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

local function ai_panel_data(ai: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(ai, AI_CHANNEL), "station AI panel is open"))
    return ui_controls.record(panel.data)
end

local function ai_device_at(ai: number, x: number, y: number): ui_controls.Record?
    for _, device in ui_controls.rows(ai_panel_data(ai).devices) do
        if device.x == x and device.y == y then
            return device
        end
    end
    return nil
end

local function rack_prefix(player: number): string
    local doc = assert(t.ui_document(player), "rack UI document open")
    return "doc/" .. tostring(doc.document) .. "/" .. tostring(doc.generation)
end

local function rack_data(player: number, label: string): ui_controls.Record
    local ui_state = ui_controls.record(assert(t.ui(player), "rack UI open: " .. label))
    return ui_controls.record(assert(ui_state.data, "rack UI data: " .. label))
end

local function bay_at(data: ui_controls.Record, bay: number): ui_controls.Record
    local bays = ui_controls.rows(data.bays)
    return assert(bays[bay], "bay " .. tostring(bay) .. " present")
end

local function open_rack(player: number, x: number, y: number): (number, string)
    local rack = assert(t.structure_at(x, y), "rack present at " .. tostring(x) .. "," .. tostring(y))
    local target = assert(t.target_at(player, x, y, "research_server_rack"), "rack visible")
    t.click(player, x, y, target)
    t.run_ticks(2)
    return rack.entity, rack_prefix(player)
end

local function insert_server(player: number, prefix: string, bay: number): ()
    t.give(player, "research_server")
    t.run_ticks(1)
    t.ui_press(player, prefix .. "/bay/" .. tostring(bay) .. "/insert")
    t.run_seconds(0.6)
end

local function console_data(player: number, tag: string): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, CONSOLE_CHANNEL), "console open: " .. tag))
    return ui_controls.record(panel.data)
end

local function open_console(player: number, x: number, y: number): string
    local target = assert(t.target_at(player, x, y, "research_console"), "research console visible")
    t.click(player, x, y, target)
    t.run_ticks(3)
    local scope = assert(t.ui_document(player, CONSOLE_CHANNEL), "console document scope")
    return "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
end

local function currency_total(currency_id: string, after_index: number?): number
    local rows = t.ledger_rows("unlock_deposited")
    local start_idx = if after_index ~= nil then after_index + 1 else 1
    local sum = 0
    for idx = start_idx, #rows do
        local row = ui_controls.record(rows[idx])
        if row.currency == currency_id then
            sum += ui_controls.number(row.total_amount)
        end
    end
    return sum
end

local function eventually(holds: () -> boolean, seconds: number): boolean
    local waited = 0.0
    while not holds() do
        if waited >= seconds then
            return false
        end
        t.run_seconds(0.2)
        waited += 0.2
    end
    return true
end

-- ---------------------------------------------------------------
-- 1. Pure tuning and `research.rack` validator checks
-- ---------------------------------------------------------------
local palette_mod = ui_controls.record(t.content_module("colors/palette"))
local ai_tree_mod = ui_controls.record(t.content_module("research/ai_tree"))
local tuning_mod = ui_controls.record(t.content_module("research/tuning"))
local palette_dept_hex = palette_mod.department_hex :: (string) -> string
local ai_palette_hexes = (ai_tree_mod.palette_hexes :: () -> ui_controls.Record)()
assert(ai_tree_mod.CURRENCY_HEX == palette_dept_hex("ai"), "AI currency hex sourced from palette.luau")
assert(ai_palette_hexes.ai == palette_dept_hex("ai"), "AI palette map includes canonical ai hex")
assert(tuning_mod.AI_TREE_ID == AI_TREE_ID, "AI tree id matches contract")
assert(tuning_mod.AI_HIDDEN_TREE_ID == AI_HIDDEN_TREE_ID, "hidden AI tree id matches contract")
assert(tuning_mod.AI_CURRENCY_ID == PTS_AI, "AI currency id matches contract")
assert(
    tuning_mod.AI_CURRENCY_LABEL_KEY == "lunatic/tfs:research.currency.ai",
    "AI currency label key avoids currency registry collision"
)
assert(tuning_mod.RACK_SERVICE == "research.rack", "rack service id matches contract")
assert(tuning_mod.RACK_REPLY_KIND == "research.rack.status", "rack reply kind matches contract")

local console_actions = ui_controls.record(tuning_mod.CONSOLE_ACTIONS)
assert(console_actions.view_mode == 16, "console exposes view_mode action ceiling")

local ai_nodes = ui_controls.rows(tuning_mod.AI_NODES)
assert(#ai_nodes == 3, "normal AI tree defines 3 structural scaffolding nodes")
local seen_coords: { [string]: boolean } = {}
for _, node in ai_nodes do
    local pos = ui_controls.record(node.pos)
    local x = ui_controls.number(pos.x)
    local y = ui_controls.number(pos.y)
    assert(x >= 0 and y >= 0 and x % 1 == 0 and y % 1 == 0, "AI node coords are non-negative integers")
    local key = tostring(x) .. "," .. tostring(y)
    assert(not seen_coords[key], "AI node coords do not overlap: " .. key)
    seen_coords[key] = true
end
assert(#ui_controls.rows(tuning_mod.AI_HIDDEN_NODES) == 1, "hidden AI tree defines 1 probe node")

local valid_rack_request = tuning_mod.valid_rack_request :: (unknown) -> boolean
assert(valid_rack_request({ op = "status" }), "status request accepted")
assert(valid_rack_request({ op = "set_ai_share", bay = 1, pct = 50 }), "valid share request accepted")
assert(not valid_rack_request({ op = "set_ai_share", bay = 0, pct = 50 }), "bay 0 rejected")
assert(not valid_rack_request({ op = "set_ai_share", bay = 11, pct = 50 }), "bay 11 rejected")
assert(not valid_rack_request({ op = "set_ai_share", bay = 1, pct = -1 }), "negative pct rejected")
assert(not valid_rack_request({ op = "set_ai_share", bay = 1, pct = 101 }), "over-100 pct rejected")
assert(
    not valid_rack_request({ op = "set_ai_share", bay = 1, pct = 50, extra = true }),
    "extra request keys rejected"
)

-- ---------------------------------------------------------------
-- 2. Two isolated networks:
--    Room A (x=1..6): AI on access_point (3,1) -> router (4,1) -> AP (5,1)
--                     -> Rack A (5,2), Core A (2,3), Console A (3,3).
--    Room B (x=8..12): Separate APN (12,2) + AP (10,1) -> Rack B (9,2),
--                      Core B (11,3). No AI on Network B.
-- ---------------------------------------------------------------
local DUAL_AI_MAP = [==[(
    name: "research AI dual-network bench",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "##############",
                "#G.....#....G#",
                "#..oo..#..o..#",
                "#......#.....#",
                "#......#.....#",
                "##############",
            ],
            painted: [(5, 2, "room"), (9, 2, "room")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 12, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 12, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "apn"),
                (3, 1, "access_point", { "device_link_1": "network_card" }),
                (3, 1, "player_spawn", { "jobs": "ai" }),
                (5, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (5, 2, "research_server_rack"),
                (4, 3, "player_spawn", { "jobs": "research_director" }),
                (2, 4, "player_spawn", { "jobs": "scientist" }),
                (12, 2, "apn"),
                (10, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (9, 2, "research_server_rack"),
                (9, 3, "player_spawn", { "jobs": "assistant" }),
            ],
            machines: [
                (4, 1, "network_router", { "device_link_1": "network_card" }),
                (2, 3, "research_core"),
                (3, 3, "research_console"),
                (11, 3, "research_core"),
            ],
            links: [
                (4, 1, 3, 1),
                (4, 1, 5, 1),
                (5, 1, 5, 2),
                (5, 1, 2, 3),
                (5, 1, 3, 3),
                (10, 1, 9, 2),
                (10, 1, 11, 3),
            ],
        ),
    ],
    roof: [
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
    ],
    blends: {
        "room": (rows: [("o2", 26.19), ("n2", 98.53)], temperature_k: 293.15, amount: total),
    },
)]==]

t.world(DUAL_AI_MAP, 0, "space_station")
local ai = t.join("ai")
local rd = t.join("research_director")
local sci = t.join("scientist")
local crew = t.join("assistant")

local _ = t.received(ai)
local _ = t.received(rd)
local _ = t.received(sci)
t.run_seconds(3)

local ai_x, ai_y = t.pos(ai)
assert(ai_x == 3 and ai_y == 1, "AI seated on explicit access_point spawn marker")
assert(assert(t.body(ai)).plan == "station_ai", "AI uses station_ai body")
assert(ai_panel_data(ai).online == true, "AI console is online on Network A")
local ai_mac = ui_controls.text(ai_panel_data(ai).host)
assert(#ai_mac > 0, "AI reports its host hub MAC")

-- (a) AI moves Rack A bay 1 share over `research.rack`, rack window displays
--     true ai_share and last_changer == ai_mac, and AI earns research.pts.ai.
local rack_a_id, rack_a_prefix = open_rack(rd, 5, 2)
insert_server(rd, rack_a_prefix, 1)
local bay_a_before = bay_at(rack_data(rd, "rack_a_init"), 1)
assert(ui_controls.number(bay_a_before.ai_share) == 0, "Rack A bay 1 starts at 0% ai_share")
assert(ui_controls.text(bay_a_before.last_changer) == "", "Rack A bay 1 starts with empty last_changer")

t.ui_press(ai, "ai/tab/network")
t.run_seconds(0.25)
local rack_a_row = assert(ai_device_at(ai, 5, 2), "AI sees Rack A on Network A")
local rack_a_mac = ui_controls.text(rack_a_row.mac)
t.ui_press(ai, "ai/device/" .. rack_a_mac)
t.run_seconds(0.25)
t.ui_press(ai, "ai/do/rack.share.1.100")
assert(
    eventually(function()
        local b1 = bay_at(rack_data(rd, "rack_a_poll"), 1)
        return ui_controls.number(b1.ai_share) == 100
    end, 4),
    "AI moving bay 1 share over research.rack updates Rack A ai_share to 100%"
)
local bay_a_after = bay_at(rack_data(rd, "rack_a_after_tamper"), 1)
assert(
    ui_controls.text(bay_a_after.last_changer) == ai_mac,
    "Rack A window names the AI host MAC as last_changer: got "
        .. tostring(bay_a_after.last_changer)
        .. ", want "
        .. ai_mac
)

local ai_pts_before = currency_total(PTS_AI)
t.run_seconds(8)
local ai_pts_earned = currency_total(PTS_AI) - ai_pts_before
assert(ai_pts_earned >= 1, "AI earned research.pts.ai from AI-shared Rack A bay: " .. tostring(ai_pts_earned))

-- Check AI's own Research tab shows the owner feed with balance > 0.
local ai_mirror = new_mirror()
t.ui_press(ai, "ai/tab/research")
t.run_seconds(0.25)
drain_unlock_frames(ai, ai_mirror)
assert(ai_mirror.active, "AI Research tab opens owner unlock feed")
assert(ai_mirror.tree_id == AI_TREE_ID, "AI owner feed displays lunatic/tfs:research.ai")
assert(ai_mirror.show_affordable == true, "AI owner feed shows affordability")
assert((ai_mirror.balances[PTS_AI] or 0) >= 1, "AI owner feed shows earned research.pts.ai balance")

-- (b) AI on Network A is refused changing Rack B on isolated Network B (separate APN),
--     and unauthorized raw sends to Rack A are also refused by `server_rack.on_delivery`.
local rack_b_id, rack_b_prefix = open_rack(crew, 9, 2)
insert_server(crew, rack_b_prefix, 1)
t.ui_press(ai, "ai/tab/network")
t.run_seconds(0.25)
assert(ai_device_at(ai, 9, 2) == nil, "isolated Rack B does not appear on AI's Network A directory")

local cross_refused = t.staff_action(rd, "lunatic/tfs:research_ai_rack_share", {
    target = t.body_id(ai),
    args = { rack = rack_b_id, bay = 1, pct = 100 },
})
assert(not cross_refused.ok, "AI on Network A is refused changing isolated Rack B ai_share")

-- Also probe raw delivery bypassing client tree filter (isolated Rack B + unauthorized local Rack A).
local _raw_cross = t.staff_action(rd, "lunatic/tfs:research_ai_rack_share", {
    target = t.body_id(ai),
    args = { rack = rack_b_id, bay = 1, pct = 100, raw = 1 },
})
local _raw_local = t.staff_action(rd, "lunatic/tfs:research_ai_rack_share", {
    target = t.body_id(ai),
    args = { rack = rack_a_id, bay = 1, pct = 25, raw = 1 },
})
t.run_seconds(1)
local bay_b_after_cross = bay_at(rack_data(crew, "rack_b_after_cross"), 1)
assert(ui_controls.number(bay_b_after_cross.ai_share) == 0, "isolated Rack B ai_share stays 0% after raw tamper")
assert(ui_controls.text(bay_b_after_cross.last_changer) == "", "isolated Rack B last_changer stays empty")
assert(
    ui_controls.number(bay_at(rack_data(rd, "rack_a_after_unauth"), 1).ai_share) == 100,
    "unauthorized raw send without single-use order leaves Rack A ai_share unchanged"
)

-- (c) No-AI Network B routes 100% of ai_share to station points (and 0 to AI).
-- Stop Rack A bay 1 from sending more AI points during the Network B measurement window.
t.ui_press(ai, "ai/device/" .. rack_a_mac)
t.run_seconds(0.25)
t.ui_press(ai, "ai/do/rack.share.1.0")
assert(
    eventually(function()
        return ui_controls.number(bay_at(rack_data(rd, "rack_a_zero"), 1).ai_share) == 0
    end, 4),
    "AI restores Rack A bay 1 to 0% ai_share"
)
t.ui_press(crew, rack_b_prefix .. "/bay/1/slot")
t.run_ticks(1)
t.ui_press(crew, rack_b_prefix .. "/bay/1/share/max")
t.run_seconds(0.6)
assert(
    ui_controls.number(bay_at(rack_data(crew, "rack_b_max"), 1).ai_share) == 100,
    "Rack B bay 1 set to 100% ai_share on no-AI Network B"
)
local led_mark = #t.ledger_rows("unlock_deposited")
t.run_seconds(8)
assert(
    currency_total(PTS_GENERAL, led_mark) >= 2,
    "no-AI Network B routes 100% of ai_share to station general points"
)
assert(
    currency_total(PTS_AI, led_mark) == 0,
    "isolated Network B deposits 0 points to Network A AI"
)

-- (d) RD opens research_console, switches to ai_inspector, sees normal AI unlock
--     with ZERO currencies/balances, ZERO costs, and ZERO affordable marks.
--     Non-RD (scientist) cannot switch to ai_inspector.
local deposit_res = t.staff_action(rd, "lunatic/tfs:research_ai_deposit", {
    target = t.body_id(ai),
    args = { amount = 25 },
})
assert(deposit_res.ok, "staff AI point deposit succeeded")
t.run_ticks(2)

local _sci_prefix = open_console(sci, 3, 3)
local sci_view = console_data(sci, "sci_open")
assert(sci_view.can_unlock == false, "scientist is read-only on research_console")
assert(sci_view.view_mode == "station", "scientist defaults to station view")
assert(sci_view.ai_present == true, "research_console detects hosted AI on Network A")
local sci_scope = assert(t.ui_document(sci, CONSOLE_CHANNEL), "scientist console scope")
local sci_ai_btn = ui_controls.find(sci, "/view-mode/ai_inspector", sci_scope)
assert(sci_ai_btn ~= nil and sci_ai_btn.disabled == true, "AI inspector button is disabled for non-RD")

t.ui_close(rd)
t.run_ticks(2)
local rd_prefix = open_console(rd, 3, 3)
local _ = t.received(rd, "UnlockTreeSnapshot")
local rd_station_view = console_data(rd, "rd_station")
assert(rd_station_view.view_mode == "station", "RD opens research_console in station mode")
assert(rd_station_view.ai_present == true, "RD sees AI present on Network A")
assert(ui_controls.text(rd_station_view.ai_mac) == ai_mac, "console reports AI host MAC")

local rd_ai_mirror = new_mirror()
t.ui_press(rd, rd_prefix .. "/view-mode/ai_inspector")
t.run_ticks(4)
drain_unlock_frames(rd, rd_ai_mirror)

local rd_insp_view = console_data(rd, "rd_inspector")
assert(rd_insp_view.view_mode == "ai_inspector", "RD switched research_console to ai_inspector")
assert(rd_insp_view.tree_id == AI_TREE_ID, "RD inspector targets normal AI tree")
assert(rd_insp_view.perspective == "rd_inspector", "RD inspector uses rd_inspector perspective")
assert(rd_ai_mirror.active and rd_ai_mirror.tree_id == AI_TREE_ID, "RD receives AI tree snapshot")
assert(rd_ai_mirror.show_affordable == false, "RD inspector disables show_affordable")
assert(not rd_ai_mirror.ever_saw_currency and rd_ai_mirror.currency_count == 0, "RD sees ZERO currencies/balances")
assert(not rd_ai_mirror.ever_saw_cost, "RD sees ZERO node costs")
assert(not rd_ai_mirror.ever_saw_affordable, "RD sees ZERO affordable marks")
assert(
    rd_ai_mirror.nodes.ai_core_link ~= nil
        and rd_ai_mirror.nodes.ai_core_link.status == "available"
        and rd_ai_mirror.nodes.ai_core_link.rank == 0,
    "RD initially sees ai_core_link locked/available (rank 0)"
)

-- AI switches to Research tab and unlocks `ai_core_link` (cost 10 AI pts).
t.ui_press(ai, "ai/tab/research")
t.run_seconds(0.25)
drain_unlock_frames(ai, ai_mirror)
local ai_bal_before_unlock = ai_mirror.balances[PTS_AI] or 0
assert(ai_bal_before_unlock >= 25, "AI has seeded balance before unlocking: " .. tostring(ai_bal_before_unlock))
local core_link_node = assert(ai_mirror.nodes.ai_core_link, "AI sees ai_core_link")
t.ui_press(ai, "ai/research/tree/node/" .. tostring(core_link_node.display_index))
t.ui_press(ai, "ai/research/tree/unlock")
t.run_seconds(0.6)

drain_unlock_frames(ai, ai_mirror)
assert(
    ai_mirror.nodes.ai_core_link.status == "unlocked" and ai_mirror.nodes.ai_core_link.rank == 1,
    "AI unlocked ai_core_link on its Mind"
)
assert(
    ai_mirror.balances[PTS_AI] == ai_bal_before_unlock - 10,
    "unlocking ai_core_link spent 10 research.pts.ai"
)

-- RD immediately sees the normal unlock with STILL zero currencies, costs, or affordable marks.
drain_unlock_frames(rd, rd_ai_mirror)
assert(
    rd_ai_mirror.nodes.ai_core_link.status == "unlocked" and rd_ai_mirror.nodes.ai_core_link.rank == 1,
    "RD inspector observes AI's normal ai_core_link unlock"
)
assert(not rd_ai_mirror.ever_saw_currency, "RD still received ZERO currency balances after AI unlock")
assert(not rd_ai_mirror.ever_saw_cost, "RD still received ZERO cost clauses after AI unlock")
assert(not rd_ai_mirror.ever_saw_affordable, "RD still received ZERO affordable marks after AI unlock")

-- (f) Unlocking `hidden_probe` in `lunatic/tfs:research.ai_hidden` (spending 5 shared
--     research.pts.ai!) changes ZERO frames/bytes RD receives on `rd_inspector`.
local _ = t.received(rd)
local bal_before_hidden = ai_mirror.balances[PTS_AI] or 0
local hidden_res = t.staff_action(rd, "lunatic/tfs:research_ai_hidden_unlock", {
    target = t.body_id(ai),
})
assert(hidden_res.ok, "hidden_probe unlocked on AI Mind's hidden tree")
t.run_seconds(1.5)

drain_unlock_frames(ai, ai_mirror)
assert(
    ai_mirror.balances[PTS_AI] == bal_before_hidden - 5,
    "hidden_probe spent 5 from shared research.pts.ai balance"
)
local rd_frames_during_hidden = t.received(rd, "UnlockTreeSnapshot")
assert(
    #rd_frames_during_hidden == 0,
    "hidden tree unlock emits ZERO UnlockTreeSnapshot frames to RD inspector, got "
        .. tostring(#rd_frames_during_hidden)
)

-- (e) AI keeps its unlocks and balance when its Mind moves to a new body via
--     `"ghost"` observe round-trip (`sim.control.seat`).
local home_body = t.body_id(ai)
local bal_before_ghost = ai_mirror.balances[PTS_AI] or 0
assert(t.ui(ai, GHOST_CHANNEL) ~= nil, "living station_ai is offered the ghost observe panel")
local ghost_leave_scope = assert(t.ui_document(ai, GHOST_CHANNEL), "ghost document scope before leave")
ui_controls.press(ai, "/action/0", nil, ghost_leave_scope)
t.run_ticks(6)
assert(assert(t.body(ai)).plan == "room_observer", "AI Mind moved into room_observer body")
assert(t.body_id(ai) ~= home_body, "AI Mind occupies a new body id while observing")

local ghost_return_scope = assert(t.ui_document(ai, GHOST_CHANNEL), "ghost document scope before return")
ui_controls.press(ai, "/action/0", nil, ghost_return_scope)
t.run_ticks(6)
assert(assert(t.body(ai)).plan == "station_ai", "AI Mind returned to station_ai body")
assert(t.body_id(ai) == home_body, "AI Mind returned to its original station_ai core body")

t.run_seconds(1.5)
t.ui_press(ai, "ai/tab/network")
t.run_seconds(0.25)
local ai_mirror_after = new_mirror()
local _ = t.received(ai, "UnlockTreeSnapshot")
t.ui_press(ai, "ai/tab/research")
t.run_seconds(0.25)
drain_unlock_frames(ai, ai_mirror_after)
local core_after = assert(ai_mirror_after.nodes.ai_core_link, "AI sees ai_core_link after Mind round-trip")
assert(
    ai_mirror_after.active and core_after.status == "unlocked" and core_after.rank == 1,
    "AI retains unlocked ai_core_link after Mind body round-trip"
)
assert(
    ai_mirror_after.balances[PTS_AI] == bal_before_ghost,
    "AI retains exact research.pts.ai balance after Mind body round-trip"
)

-- RD inspector remains accurate and leak-free after AI Mind returns.
t.ui_press(rd, rd_prefix .. "/view-mode/station")
t.run_ticks(4)
local _ = t.received(rd, "UnlockTreeSnapshot")
local rd_ai_mirror_after = new_mirror()
t.ui_press(rd, rd_prefix .. "/view-mode/ai_inspector")
t.run_ticks(4)
drain_unlock_frames(rd, rd_ai_mirror_after)
local rd_core_after = assert(
    rd_ai_mirror_after.nodes.ai_core_link,
    "RD inspector sees ai_core_link after AI Mind round-trip"
)
assert(
    rd_ai_mirror_after.active and rd_core_after.status == "unlocked" and rd_core_after.rank == 1,
    "RD inspector still sees AI's unlocked ai_core_link after Mind round-trip"
)
assert(
    not rd_ai_mirror_after.ever_saw_currency
        and not rd_ai_mirror_after.ever_saw_cost
        and not rd_ai_mirror_after.ever_saw_affordable,
    "RD inspector stays leak-free after Mind round-trip"
)

-- (g) `ai_tree.deposit_points` notifies and updates open AI Research feeds cleanly.
local bal_before_live_dep = ai_mirror_after.balances[PTS_AI] or 0
local dep_live = t.staff_action(rd, "lunatic/tfs:research_ai_deposit", {
    target = t.body_id(ai),
    args = { amount = 20 },
})
assert(dep_live.ok, "live AI point deposit succeeded")
t.run_ticks(3)
drain_unlock_frames(ai, ai_mirror_after)
assert(
    ai_mirror_after.balances[PTS_AI] == bal_before_live_dep + 20,
    "ai_tree.deposit_points refreshes AI unlock feed balance immediately"
)

-- (h) Pack MAJOR #1: RD swapping RD ID for scientist ID immediately downgrades
--     `ai_inspector` -> `station` BEFORE AI mutation, leaking zero AI frames;
--     dropping the remaining ID closes the console immediately before mutation.
t.give(rd, "id_scientist", 2)
t.run_ticks(2)
t.unequip(rd, "id")
t.drop(rd)
t.run_ticks(3)
local rd_after_swap = console_data(rd, "rd_id_swap_downgrade")
assert(
    rd_after_swap.view_mode == "station" and rd_after_swap.can_unlock == false,
    "dropping RD ID while holding scientist ID downgrades ai_inspector to station immediately"
)
local _ = t.received(rd, "UnlockTreeSnapshot")
local diag_node = assert(ai_mirror_after.nodes.ai_diag_bus, "AI sees ai_diag_bus")
t.ui_press(ai, "ai/research/tree/node/" .. tostring(diag_node.display_index))
t.ui_press(ai, "ai/research/tree/unlock")
t.run_seconds(0.6)
drain_unlock_frames(ai, ai_mirror_after)
assert(ai_mirror_after.nodes.ai_diag_bus.status == "unlocked", "AI unlocked ai_diag_bus")
local rd_leaked_after_swap = t.received(rd, "UnlockTreeSnapshot")
assert(
    #rd_leaked_after_swap == 0,
    "downgraded ex-RD receives ZERO AI unlock frames on AI unlock, got "
        .. tostring(#rd_leaked_after_swap)
)

-- Drop remaining scientist ID -> console closes immediately; AI deposit leaks 0 frames.
t.swap_hands(rd)
t.drop(rd)
t.run_ticks(3)
assert(t.ui(rd, CONSOLE_CHANNEL) == nil, "dropping all IDs closes research_console immediately")
local _ = t.received(rd, "UnlockTreeSnapshot")
local dep_after_drop = t.staff_action(rd, "lunatic/tfs:research_ai_deposit", {
    target = t.body_id(ai),
    args = { amount = 15 },
})
assert(dep_after_drop.ok, "AI deposit after RD ID drop succeeded")
t.run_ticks(3)
assert(
    #t.received(rd, "UnlockTreeSnapshot") == 0,
    "ex-RD receives ZERO UnlockTreeSnapshot frames after console closed on ID drop"
)

-- (i) Pack MAJOR #2: Relocating the `station_ai` body off its host hub
--     immediately revokes an open RD `ai_inspector` console feed.
local dropped_id_target = assert(t.target_at(rd, 4, 3, "id_research_director"), "dropped RD ID on floor")
t.click(rd, 4, 3, dropped_id_target)
t.run_ticks(2)
t.equip(rd)
t.run_ticks(2)
local rd_reopen_prefix = open_console(rd, 3, 3)
t.ui_press(rd, rd_reopen_prefix .. "/view-mode/ai_inspector")
t.run_ticks(4)
assert(console_data(rd, "rd_before_reloc").view_mode == "ai_inspector", "RD re-entered ai_inspector")
local _ = t.received(rd, "UnlockTreeSnapshot")

t.staff_edit({ Move = { target = t.body_id(ai), pos = { x = 2, y = 1, z = 0 } } })
t.run_ticks(4)
local rd_after_reloc = console_data(rd, "rd_after_ai_reloc")
assert(
    rd_after_reloc.ai_present == false and rd_after_reloc.view_mode == "station",
    "relocating station_ai off its host hub revokes ai_inspector immediately"
)
local _ = t.received(rd, "UnlockTreeSnapshot")
local dep_after_reloc = t.staff_action(rd, "lunatic/tfs:research_ai_deposit", {
    target = t.body_id(ai),
    args = { amount = 10 },
})
assert(dep_after_reloc.ok, "AI deposit after AI relocation succeeded")
t.run_ticks(3)
local post_reloc_frames = t.received(rd, "UnlockTreeSnapshot")
for _, raw in post_reloc_frames do
    local frame = ui_controls.record(raw)
    local op = ui_controls.text(frame.op)
    local payload = ui_controls.record(frame.value)
    if op == "replace" then
        assert(
            ui_controls.text(payload.tree_id) ~= AI_TREE_ID,
            "RD must not receive AI tree Replace after AI relocation"
        )
    elseif op == "set" then
        local delta = if payload.value ~= nil then ui_controls.record(payload.value) else payload
        -- `rd_inspector` has `visible_currencies = {}`, so currency-only deltas
        -- can only originate from the live station rack on `research.station`.
        assert(
            delta.nodes == nil or #ui_controls.rows(delta.nodes) == 0,
            "RD must not receive node deltas on AI deposit after AI relocation"
        )
    end
end
local reloc_scope = assert(t.ui_document(rd, CONSOLE_CHANNEL), "RD console scope after AI relocation")
local insp_tab = ui_controls.find(rd, "/view-mode/ai_inspector", reloc_scope)
assert(
    insp_tab == nil or insp_tab.disabled == true,
    "ai_inspector tab is disabled while station_ai is off its host hub"
)
assert(#t.script_errors() == 0, "no script errors in dual-network AI research spec")

-- ---------------------------------------------------------------
-- 3. `apn` host parity: AI hosted on a powered `apn` with network_card
--    issues addressed `research.rack` share changes identically to access_point.
-- ---------------------------------------------------------------
local APN_HOST_MAP = [==[(
    name: "research AI apn host parity",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "##########",
                "#G.......#",
                "#...o.o..#",
                "#........#",
                "##########",
            ],
            painted: [(5, 2, "room")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (2, 1, "apn", { "device_link_1": "network_card" }),
                (2, 1, "player_spawn", { "jobs": "ai" }),
                (5, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (5, 2, "research_server_rack"),
                (5, 3, "player_spawn", { "jobs": "assistant" }),
            ],
            machines: [
                (4, 1, "network_router", { "device_link_1": "network_card" }),
                (6, 3, "research_core"),
            ],
            links: [
                (4, 1, 2, 1),
                (4, 1, 5, 1),
                (5, 1, 5, 2),
                (5, 1, 6, 3),
            ],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
        "..........",
    ],
    blends: {
        "room": (rows: [("o2", 26.19), ("n2", 98.53)], temperature_k: 293.15, amount: total),
    },
)]==]

t.world(APN_HOST_MAP, 0, "space_station")
local apn_ai = t.join("ai")
local apn_crew = t.join("assistant")
t.run_seconds(3)

local ax, ay = t.pos(apn_ai)
assert(ax == 2 and ay == 1, "AI seated on powered APN host")
assert(ai_panel_data(apn_ai).online == true, "APN-hosted AI console is online")
local apn_mac = ui_controls.text(ai_panel_data(apn_ai).host)
local _apn_rack_id, apn_rack_prefix = open_rack(apn_crew, 5, 2)
insert_server(apn_crew, apn_rack_prefix, 1)

t.ui_press(apn_ai, "ai/tab/network")
t.run_seconds(0.25)
local apn_rack_row = assert(ai_device_at(apn_ai, 5, 2), "APN-hosted AI sees rack on network")
t.ui_press(apn_ai, "ai/device/" .. ui_controls.text(apn_rack_row.mac))
t.run_seconds(0.25)
t.ui_press(apn_ai, "ai/do/rack.share.1.100")
assert(
    eventually(function()
        return ui_controls.number(bay_at(rack_data(apn_crew, "apn_rack"), 1).ai_share) == 100
    end, 4),
    "APN-hosted AI updates rack bay 1 ai_share via research.rack"
)
assert(
    ui_controls.text(bay_at(rack_data(apn_crew, "apn_rack_changer"), 1).last_changer) == apn_mac,
    "APN-hosted AI change records the APN MAC as last_changer"
)
local apn_pts_before = currency_total(PTS_AI)
t.run_seconds(8)
assert(currency_total(PTS_AI) > apn_pts_before, "APN-hosted AI earns research.pts.ai from shared bay")
assert(#t.script_errors() == 0, "no script errors in APN parity spec")
