-- Research demo lab fixture verification (`tests/maps/research_demo.ron`):
-- boots the unified R&D lab in `space_station` mode, joins RD, scientist, and
-- AI players, verifies spawns, power, network connectivity, docked floppy,
-- room/pipe/vacuum rack sinks, specialized and AI-shared point generation,
-- organic unlock + `.rd` backup save + RD AI inspector, protolathe printing,
-- and zero script errors.
local clock = require("@helpers/clock")
local ui_controls = require("@helpers/ui_controls")

local AI_CHANNEL = "station_ai"
local CONSOLE_CHANNEL = "research_console"
local LATHE_CHANNEL = "protolathe"
local STATION_TREE_ID = "lunatic/tfs:research.station"
local AI_TREE_ID = "lunatic/tfs:research.ai"
local PTS_GENERAL = "lunatic/tfs:research.pts.general"
local PTS_ENGINEERING = "lunatic/tfs:research.pts.engineering"
local PTS_MEDICAL = "lunatic/tfs:research.pts.medical"
local PTS_SECURITY = "lunatic/tfs:research.pts.security"
local PTS_SUPPLY = "lunatic/tfs:research.pts.supply"
local PTS_SCIENCE = "lunatic/tfs:research.pts.science"
local PTS_AI = "lunatic/tfs:research.pts.ai"

type NodeMirror = {
    display_index: number,
    id: string,
    status: string,
    rank: number,
}

type FeedMirror = {
    active: boolean,
    tree_id: string?,
    show_affordable: boolean?,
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
        tree_id = nil,
        show_affordable = nil,
        ever_saw_currency = false,
        ever_saw_cost = false,
        ever_saw_affordable = false,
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
                mirror.tree_id = ui_controls.text(snap.tree_id)
                mirror.show_affordable = snap.show_affordable == true
                local cur_rows = ui_controls.rows(snap.currencies)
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
                    if node.costs ~= nil and #ui_controls.rows(node.costs) > 0 then
                        mirror.ever_saw_cost = true
                    end
                    if type(node.affordable) == "boolean" then
                        mirror.ever_saw_affordable = true
                    end
                    local entry: NodeMirror = {
                        display_index = idx,
                        id = nid,
                        status = ui_controls.text(node.status),
                        rank = ui_controls.number(node.rank),
                    }
                    mirror.node_by_index[idx] = entry
                    mirror.nodes[nid] = entry
                end
            elseif op == "set" then
                local payload = ui_controls.record(frame.value)
                local delta = if payload.value ~= nil then ui_controls.record(payload.value) else payload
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
                                mirror.ever_saw_affordable = true
                            end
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

local function ai_panel_data(ai: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(ai, AI_CHANNEL), "station AI panel open"))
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

local function console_data(player: number, tag: string): ui_controls.Record
    local panel = ui_controls.record(
        assert(t.ui(player, CONSOLE_CHANNEL), "research console open: " .. tag)
    )
    return ui_controls.record(panel.data)
end

local function open_console(player: number, x: number, y: number): string
    local target = assert(t.target_at(player, x, y, "research_console"), "research console visible")
    t.click(player, x, y, target)
    t.run_ticks(3)
    local scope = assert(t.ui_document(player, CONSOLE_CHANNEL), "console document scope")
    return "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
end

local function open_rack(player: number, x: number, y: number): string
    local target = assert(t.target_at(player, x, y, "research_server_rack"), "server rack visible")
    t.click(player, x, y, target)
    t.run_ticks(2)
    local scope = assert(t.ui_document(player), "rack document scope")
    return "doc/" .. tostring(scope.document) .. "/" .. tostring(scope.generation)
end

local function rack_data(player: number, tag: string): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player), "rack UI open: " .. tag))
    return ui_controls.record(assert(panel.data, "rack UI data: " .. tag))
end

local function bay_at(data: ui_controls.Record, bay: number): ui_controls.Record
    local bays = ui_controls.rows(data.bays)
    return assert(bays[bay], "bay " .. tostring(bay) .. " present")
end

local function step_x(player: number, target_x: number): ()
    for _ = 1, 20 do
        local x = t.pos(player)
        if x == target_x then
            return
        end
        t.move(player, if x < target_x then "east" else "west")
        t.run_ticks(6)
    end
    local fx = t.pos(player)
    assert(fx == target_x, "expected x=" .. tostring(target_x) .. ", got " .. tostring(fx))
end

local function step_y(player: number, target_y: number): ()
    for _ = 1, 12 do
        local _, y = t.pos(player)
        if y == target_y then
            return
        end
        t.move(player, if y < target_y then "south" else "north")
        t.run_ticks(6)
    end
    local _, fy = t.pos(player)
    assert(fy == target_y, "expected y=" .. tostring(target_y) .. ", got " .. tostring(fy))
end

local function cross_door_x(player: number, door_x: number, dir: "east" | "west"): ()
    t.move(player, dir)
    t.run_ticks(clock.deadline_ticks(0.6) + 4)
    local dest = if dir == "east" then door_x + 1 else door_x - 1
    step_x(player, dest)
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

local function has_message(messages: { string }, needle: string): boolean
    for _, line in messages do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------
-- 1. Boot `research_demo.ron` and join AI, RD, and scientist
-- ---------------------------------------------------------------
t.world_file("research_demo.ron", 0, "space_station")
local ai = t.join("ai")
local rd = t.join("research_director")
local sci = t.join("scientist")

local _ = t.received(ai)
local _ = t.received(rd)
local _ = t.received(sci)
t.run_seconds(3.0)

-- Spawns and AI hub seat.
local ai_x, ai_y = t.pos(ai)
assert(ai_x == 18 and ai_y == 1, "AI seated on explicit hub spawn at (18, 1)")
assert(assert(t.body(ai)).plan == "station_ai", "AI occupies station_ai body")
assert(ai_panel_data(ai).online == true, "AI console is online on lab router")
local ai_mac = ui_controls.text(ai_panel_data(ai).host)
assert(#ai_mac > 0, "AI reports its hosting hub MAC")

local rdx, rdy = t.pos(rd)
assert(rdx == 6 and rdy == 4, "RD spawns south of research console at (6, 4)")
local scix, sciy = t.pos(sci)
assert(scix == 7 and sciy == 4, "scientist spawns beside console and protolathe at (7, 4)")

-- Key machines, structures, and room/vacuum pressure split.
assert(assert(t.machine_at(2, 3)).id == "research_core", "research_core present at (2, 3)")
assert(assert(t.machine_at(4, 3)).id == "programming_terminal", "programming_terminal present at (4, 3)")
assert(assert(t.machine_at(6, 3)).id == "research_console", "research_console present at (6, 3)")
assert(assert(t.machine_at(8, 3)).id == "protolathe", "protolathe present at (8, 3)")
assert(assert(t.structure_at(12, 3)).id == "research_server_rack", "room-cooled rack at (12, 3)")
assert(assert(t.structure_at(13, 7)).id == "research_server_rack", "pipe-cooled rack at (13, 7)")
assert(assert(t.structure_at(18, 7)).id == "research_server_rack", "vacuum chamber rack at (18, 7)")
assert(assert(t.structure_at(11, 7)).id == "thermomachine", "coolant thermomachine at (11, 7)")

local hall_p = t.room_pressure(12, 3)
assert(hall_p ~= nil and hall_p > 90.0, "room-cooled rack stands in breathable station air")
local vac_p = t.room_pressure(18, 7)
assert(vac_p ~= nil and vac_p < 1.0, "vacuum chamber rack stands in sealed vacuum")
local vac_door = assert(t.door_at(16, 7), "vacuum chamber glass airlock present")
assert(vac_door.powered and not vac_door.open, "vacuum chamber airlock is powered and sealed")

-- AI sees all three server racks across the unified device network.
t.ui_press(ai, "ai/tab/network")
t.run_seconds(0.25)
assert(ai_device_at(ai, 12, 3) ~= nil, "AI sees Room-Cooled Rack on network")
local pipe_rack_row = assert(ai_device_at(ai, 13, 7), "AI sees Pipe-Cooled Rack on network")
assert(ai_device_at(ai, 18, 7) ~= nil, "AI sees Vacuum Chamber Rack on network")
local pipe_rack_mac = ui_controls.text(pipe_rack_row.mac)

-- ---------------------------------------------------------------
-- 2. Scientist inspects live console & prints basic part on protolathe
-- ---------------------------------------------------------------
local sci_mirror = new_mirror()
open_console(sci, 6, 3)
local sci_view = console_data(sci, "sci_open")
assert(sci_view.powered == true and sci_view.connected == true, "research console powered and linked to core")
assert(sci_view.can_unlock == false, "scientist is read-only on research console")
assert(sci_view.disk_loaded == true, "research_core opens with docked backup floppy")
assert(sci_view.ai_present == true, "console detects hosted AI on lab network")
assert(drain_unlock_frames(sci, sci_mirror) >= 1, "scientist receives station unlock snapshot")
assert(sci_mirror.active and sci_mirror.tree_id == STATION_TREE_ID, "station unlock tree active")

-- Let the 9 seated blades generate points organically (>40 general pts over 24 s).
t.run_seconds(24.0)
drain_unlock_frames(sci, sci_mirror)
local organic_general = sci_mirror.balances[PTS_GENERAL] or 0
assert(
    organic_general >= 40,
    "seated racks organically generated >= 40 general points, got " .. tostring(organic_general)
)
t.ui_close(sci, CONSOLE_CHANNEL)
t.run_ticks(2)

-- Scientist uses powered, core-linked protolathe to fabricate a Tier 1 capacitor.
local lathe_target = assert(t.target_at(sci, 8, 3, "protolathe"), "protolathe visible")
t.click(sci, 8, 3, lathe_target)
t.run_ticks(4)
local lathe_panel = ui_controls.record(assert(t.ui(sci, LATHE_CHANNEL), "protolathe open"))
local lathe_view = ui_controls.record(lathe_panel.data)
assert(lathe_view.powered == true and lathe_view.connected == true, "protolathe powered and linked to core")
local lathe_scope = assert(t.ui_document(sci, LATHE_CHANNEL), "protolathe scope")
local cap_btn = assert(ui_controls.find(sci, "/print/capacitor", lathe_scope), "Tier 1 capacitor offered")
t.ui_press(sci, cap_btn.id)
t.run_seconds(3.5)
assert(count_items(8, 3, "capacitor") == 1, "protolathe printed Tier 1 capacitor")
t.ui_close(sci, LATHE_CHANNEL)
t.run_ticks(2)

-- ---------------------------------------------------------------
-- 3. RD walks to Server Hall, verifies room & pipe cooling sinks,
--    specializes blades, and AI claims Bay 4 over `research.rack`
-- ---------------------------------------------------------------
step_y(rd, 5)
step_x(rd, 9)
step_y(rd, 4)
cross_door_x(rd, 10, "east")
step_x(rd, 12)

local room_prefix = open_rack(rd, 12, 3)
local room_view = rack_data(rd, "room_rack")
assert(room_view.powered == true, "Room-Cooled Rack is powered")
assert(room_view.heat_sink == "room", "Room-Cooled Rack uses room air sink")
assert(ui_controls.number(room_view.demand_w) >= 5999.0, "3 seated blades draw >= 6000 W")
assert(ui_controls.number(room_view.satisfaction) >= 0.99, "Room-Cooled Rack receives full power")
assert(bay_at(room_view, 1).occupied and bay_at(room_view, 2).occupied and bay_at(room_view, 3).occupied, "Room-Cooled Rack opens with 3 seated blades")

local room_depts = { "engineering", "medical", "science" }
for bay = 1, 3 do
    t.ui_press(rd, room_prefix .. "/bay/" .. tostring(bay) .. "/slot")
    t.run_ticks(1)
    t.ui_press(rd, room_prefix .. "/bay/" .. tostring(bay) .. "/dept/" .. room_depts[bay])
    t.run_seconds(0.6)
end
t.ui_close(rd)
t.run_ticks(2)

step_x(rd, 13)
step_y(rd, 6)

local pipe_prefix = open_rack(rd, 13, 7)
local pipe_view = rack_data(rd, "pipe_rack")
assert(pipe_view.powered == true, "Pipe-Cooled Rack is powered")
assert(pipe_view.heat_sink == "pipe", "Pipe-Cooled Rack uses E/W coolant pipe sink")
assert(ui_controls.number(pipe_view.demand_w) >= 7999.0, "4 seated blades draw >= 8000 W")
assert(ui_controls.number(pipe_view.satisfaction) >= 0.99, "Pipe-Cooled Rack receives full power")
assert(ui_controls.number(bay_at(pipe_view, 1).temp_c) < 50.0, "E/W coolant keeps blades cool")

local pipe_depts = { "security", "cargo" }
for bay = 1, 2 do
    t.ui_press(rd, pipe_prefix .. "/bay/" .. tostring(bay) .. "/slot")
    t.run_ticks(1)
    t.ui_press(rd, pipe_prefix .. "/bay/" .. tostring(bay) .. "/dept/" .. pipe_depts[bay])
    t.run_seconds(0.6)
end

-- AI adjusts Pipe-Cooled Rack bay 4 to 100% ai_share via addressed `research.rack`.
t.ui_press(ai, "ai/device/" .. pipe_rack_mac)
t.run_seconds(0.25)
t.ui_press(ai, "ai/do/rack.share.4.100")
assert(
    eventually(function()
        return ui_controls.number(bay_at(rack_data(rd, "pipe_ai_share"), 4).ai_share) == 100
    end, 4.0),
    "AI moves Pipe-Cooled Rack bay 4 to 100% ai_share"
)
assert(
    ui_controls.text(bay_at(rack_data(rd, "pipe_changer"), 4).last_changer) == ai_mac,
    "Pipe-Cooled Rack records AI host MAC as last_changer"
)
t.ui_close(rd)
t.run_ticks(2)

-- Observe specialized station points and AI points arriving from live racks.
local ledger_mark = #t.ledger_rows("unlock_deposited")
t.run_seconds(10.0)
assert(currency_total(PTS_ENGINEERING, ledger_mark) >= 1, "engineering blade deposits engineering points")
assert(currency_total(PTS_MEDICAL, ledger_mark) >= 1, "medical blade deposits medical points")
assert(currency_total(PTS_SCIENCE, ledger_mark) >= 1, "science blade deposits science points")
assert(currency_total(PTS_SECURITY, ledger_mark) >= 1, "security blade deposits security points")
assert(currency_total(PTS_SUPPLY, ledger_mark) >= 1, "cargo blade deposits supply points")
assert(currency_total(PTS_AI, ledger_mark) >= 1, "AI-shared blade deposits AI points")

-- ---------------------------------------------------------------
-- 4. RD returns to console: unlock `root`, save `.rd` backup, inspect AI tree
-- ---------------------------------------------------------------
step_y(rd, 4)
step_x(rd, 11)
cross_door_x(rd, 10, "west")
step_y(rd, 5)
step_x(rd, 6)
step_y(rd, 4)

local rd_mirror = new_mirror()
local rd_prefix = open_console(rd, 6, 3)
drain_unlock_frames(rd, rd_mirror)
assert(rd_mirror.active, "RD sees active station unlock tree")
local root_node = assert(rd_mirror.nodes.root, "RD sees root unlock node")

local root_idx = root_node.display_index
t.ui_press(rd, rd_prefix .. "/tree/node/" .. tostring(root_idx))
t.ui_press(rd, rd_prefix .. "/tree/unlock")
t.run_seconds(1.2)
drain_unlock_frames(rd, rd_mirror)
local root_after = assert(rd_mirror.nodes.root, "RD sees root after unlock")
assert(root_after.status == "unlocked", "RD unlocks root using rack-earned points")

-- Save `.rd` backup onto research_core's docked floppy via console toolbar.
local _ = t.messages(rd)
local rd_scope = assert(t.ui_document(rd, CONSOLE_CHANNEL), "RD console scope")
local save_btn = assert(ui_controls.find(rd, "/disk-save", rd_scope), "disk-save toolbar button shown")
t.ui_press(rd, save_btn.id)
t.run_seconds(0.6)
assert(has_message(t.messages(rd), "Saved 1 research unlocks to floppy disk."), "RD saved backup to docked floppy")

-- Switch RD console to AI inspector and verify zero currency/cost/affordable leaks.
local _ = t.received(rd, "UnlockTreeSnapshot")
local ai_insp = new_mirror()
t.ui_press(rd, rd_prefix .. "/view-mode/ai_inspector")
t.run_ticks(4)
drain_unlock_frames(rd, ai_insp)
assert(ai_insp.active and ai_insp.tree_id == AI_TREE_ID, "RD inspector shows normal AI tree")
assert(
    not ai_insp.ever_saw_currency
        and not ai_insp.ever_saw_cost
        and not ai_insp.ever_saw_affordable,
    "RD inspector exposes zero AI balances, costs, or affordable marks"
)
assert(#t.script_errors() == 0, "zero script errors across research_demo.ron verification")
