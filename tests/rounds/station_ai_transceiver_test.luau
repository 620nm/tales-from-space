local ui_controls = require("@helpers/ui_controls")

local CHANNEL = "station_ai"
local UNKEYED = "lunatic/tfs:ui.station_ai.transceiver.unkeyed"
local READY = "lunatic/tfs:ui.station_ai.transceiver.ready"
local SOCKETS = "lunatic/tfs:ui.station_ai.reading.transceiver.key_sockets"
local FIT_KEY = "lunatic/tfs:ui.station_ai.repair.fit_key"
local APPLY_KEY = "lunatic/tfs:ui.station_ai.repair.apply_key"

local MAP = [==[ (
    name: "station AI transceiver diagnostics",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#G.o....#",
                "#.......#",
                "#########",
            ],
            structures: [
                (7, 3, "player_spawn", { "fallback": true }),
                (3, 1, "access_point", { "device_link_1": "network_card" }),
                (3, 1, "player_spawn", { "jobs": "ai" }),
                (4, 1, "access_point", { "device_link_1": "network_card" }),
                (2, 2, "apn", { "device_link_1": "network_card" }),
                (7, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
            ],
            machines: [
                (2, 1, "network_router", { "device_link_1": "network_card" }),
                (6, 1, "transceiver", {
                    "device_link_1": "network_card",
                    "encryption_1": "encryption_key",
                    "encryption_2": "encryption_key",
                }),
                (6, 3, "transceiver", {
                    "encryption_1": "encryption_key",
                    "encryption_2": "encryption_key",
                }),
                (5, 1, "transceiver", {
                    "device_link_1": "network_card",
                    "encryption_1": "encryption_key.common",
                    "encryption_2": "encryption_key",
                }),
            ],
            mobs: [(4, 1, "android_shell")],
            items: [(4, 2, "encryption_key.common")],
            links: [
                (2, 1, 3, 1),
                (2, 1, 4, 1),
                (2, 1, 2, 2),
                (2, 1, 7, 1),
                (7, 1, 5, 1),
                (7, 1, 6, 1),
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==]

t.world(MAP, 0, "space_station")
local ai = t.join("ai")
local crew = t.join("assistant")
assert(assert(t.body(ai)).plan == "station_ai", "the ordinary AI role seats the fixed core")
assert(t.body(crew) ~= nil, "ordinary crew joins the same station round")
t.run_seconds(3)
assert(t.ui(ai, CHANNEL) ~= nil, "the station AI opens its own diagnostics panel")
assert(t.ui(crew, CHANNEL) == nil, "ordinary crew gets no station AI panel")

local function panel_data(player: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, CHANNEL), "the AI panel is open"))
    return ui_controls.record(panel.data)
end

local function device_at(player: number, x: number, y: number): ui_controls.Record?
    for _, device in ui_controls.rows(panel_data(player).devices) do
        if device.x == x and device.y == y then
            return device
        end
    end
    return nil
end

local function focus(player: number): ui_controls.Record
    return ui_controls.record(assert(panel_data(player).focus, "the selected device has current details"))
end

local function assert_cleared_reading(reading: unknown, expected_mac: string, stage: string): ui_controls.Record
    local cleared = ui_controls.record(assert(reading, stage .. " exposes the cleared reading"))
    assert(
        ui_controls.label_reference(cleared.previous, "pack") == UNKEYED
            and ui_controls.label_reference(cleared.status, "pack") == READY
            and cleared.alert == false
            and ui_controls.text(cleared.mac) == expected_mac,
        stage .. " pairs the prior fault with the same healthy radio"
    )
    local report_tick = ui_controls.number(cleared.report_tick)
    assert(report_tick >= 0 and report_tick % 1 == 0, stage .. " retains the repairable fault occurrence tick")
    return cleared
end

local function key_socket_count(reading_rows: unknown): string?
    for _, reading in ui_controls.rows(reading_rows) do
        if ui_controls.label_reference(reading, "pack") == SOCKETS then
            return ui_controls.label_argument(reading, "count", "plain")
        end
    end
    return nil
end

local blank_alert = assert(device_at(ai, 6, 1), "the blank transceiver is on the AI's alert list")
assert(blank_alert.alert == true, "blank keys alert even while both sockets hold keys")
assert(ui_controls.label_reference(blank_alert.status, "pack") == UNKEYED, "blank keys report unkeyed")
assert(device_at(ai, 5, 1) == nil, "the usable Common transceiver is clear of the alerts list")

t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)
local network = panel_data(ai)
assert(network.count == #ui_controls.rows(network.devices), "the full access-point tree lists all its devices")
local blank = assert(device_at(ai, 6, 1), "the blank transceiver is on the full tree")
local common = assert(device_at(ai, 5, 1), "the Common transceiver is on the same full tree")
assert(blank.alert == true and ui_controls.label_reference(blank.status, "pack") == UNKEYED, "a powered blank-key transceiver alerts")
assert(common.alert == false and ui_controls.label_reference(common.status, "pack") == READY, "a powered Common key clears the alert")

local blank_mac = ui_controls.text(blank.mac)
t.ui_press(ai, "ai/device/" .. blank_mac)
t.run_ticks(2)
local selected_blank = focus(ai)
assert(ui_controls.text(selected_blank.mac) == blank_mac, "the blank transceiver is the current selection")
assert(key_socket_count(selected_blank.details) == "2", "blank keys physically occupy both encryption sockets")
t.ui_press(ai, "ai/refresh")
t.run_ticks(2)
local refreshed_blank = focus(ai)
assert(ui_controls.text(refreshed_blank.mac) == blank_mac, "refresh retains the selected transceiver")
assert(refreshed_blank.alert == true and ui_controls.label_reference(refreshed_blank.status, "pack") == UNKEYED, "refresh keeps the blank-key alert truthful")

local common_mac = ui_controls.text(common.mac)
t.ui_press(ai, "ai/device/" .. common_mac)
t.run_ticks(2)
local selected_common = focus(ai)
assert(ui_controls.text(selected_common.mac) == common_mac, "the Common transceiver can be selected")
assert(selected_common.alert == false and ui_controls.label_reference(selected_common.status, "pack") == READY, "selection reports its usable Common key")
assert(key_socket_count(selected_common.details) == "2", "the Common key and blank key occupy sockets")

t.ui_press(ai, "ai/tab/alerts")
t.run_ticks(2)
local other = assert(device_at(ai, 6, 3), "the second unkeyed radio joined the nearby access point")
local first_y = if blank_mac < ui_controls.text(other.mac) then 1 else 3
local shells = ui_controls.rows(panel_data(ai).shells)
assert(#shells == 1, "the AI sees the commissioned Cyborg on this network")
local shell = assert(shells[1], "the commissioned Cyborg is available")
local repair = ui_controls.record(assert(shell.repair, "the available shell previews local radio service"))
assert(
    repair.name == "radio transceiver"
        and repair.x == 6
        and repair.y == first_y
        and repair.z == 0
        and repair.distance == 2
        and ui_controls.label_reference(repair.status, "pack") == UNKEYED
        and ui_controls.label_reference(repair.instruction, "pack") == FIT_KEY,
    "the shell skips the nearer ready radio and breaks equal distances by address"
)
assert(repair.hand_action == nil, "a parked shell does not expose a hand action")
local shell_id = ui_controls.text(shell.id)
t.ui_press(ai, "ai/deploy/" .. shell_id)
t.run_ticks(2)
assert(t.remote(ai) ~= nil, "the AI deploys the shell through its panel")
local piloting = ui_controls.record(assert(panel_data(ai).pilot, "the panel reports the deployed shell"))
local pilot_repair = ui_controls.record(assert(piloting.repair, "deployment keeps its radio advisory"))
assert(
    pilot_repair.name == repair.name
        and pilot_repair.x == repair.x
        and pilot_repair.y == repair.y
        and pilot_repair.z == repair.z
        and pilot_repair.distance == repair.distance
        and ui_controls.label_reference(pilot_repair.status, "pack") == UNKEYED
        and ui_controls.label_reference(pilot_repair.instruction, "pack") == FIT_KEY,
    "deployment preserves the previewed unkeyed radio and key fitting instruction"
)
assert(pilot_repair.hand_action == nil, "an empty active hand cannot apply the radio repair")

t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)
t.ui_press(ai, "ai/device/" .. blank_mac)
t.run_ticks(2)
local common_key = assert(
    t.remote_target_at(ai, 4, 2, "encryption key (Common)"),
    "the deployed shell can reach the Common key on the deck"
)
t.remote_click(ai, 4, 2, common_key)
t.run_seconds(1)
assert(t.remote_target_at(ai, 4, 2, "encryption key (Common)") == nil, "the shell picks up the Common key")
local held_key_pilot = ui_controls.record(assert(panel_data(ai).pilot, "the panel keeps the active pilot"))
local held_key_repair = ui_controls.record(assert(held_key_pilot.repair, "the radio repair remains pinned"))
assert(
    ui_controls.label_reference(held_key_repair.instruction, "pack") == APPLY_KEY and held_key_repair.hand_action == "apply",
    "an active Common key is ready to apply to the radio"
)

t.ui_press(ai, "ai/recall")
t.run_ticks(2)
assert(t.remote(ai) == nil, "recall ends control before the held Common key is used")
local recalled_shell = assert(ui_controls.rows(panel_data(ai).shells)[1], "recall offers the shell again")
assert(ui_controls.text(recalled_shell.id) == shell_id, "recall offers the same shell")
local recalled_repair = ui_controls.record(assert(recalled_shell.repair, "the radio repair is still due"))
assert(
    recalled_repair.name == repair.name
        and recalled_repair.x == repair.x and recalled_repair.y == repair.y and recalled_repair.z == repair.z
        and recalled_repair.distance == repair.distance
        and ui_controls.label_reference(recalled_repair.status, "pack") == UNKEYED
        and ui_controls.label_reference(recalled_repair.instruction, "pack") == FIT_KEY,
    "recall leaves the same unkeyed radio repair outstanding"
)
assert(recalled_repair.hand_action == nil, "a parked shell cannot apply its held Common key")

t.ui_press(ai, "ai/tab/alerts")
t.run_ticks(2)
t.ui_press(ai, "ai/deploy/" .. shell_id)
t.run_ticks(2)
assert(t.remote(ai) ~= nil, "the same shell can be redeployed with the Common key held")
local redeployed = panel_data(ai)
local redeployed_pilot = ui_controls.record(assert(redeployed.pilot, "the redeployed pilot is shown"))
assert(redeployed_pilot.id == shell_id and redeployed.focus == nil, "deploy restores the same pilot without selecting a network device")
local active_repair = ui_controls.record(assert(redeployed_pilot.repair, "the redeployed pilot keeps the radio repair"))
assert(
    ui_controls.label_reference(active_repair.instruction, "pack") == APPLY_KEY and active_repair.hand_action == "apply",
    "redeployment restores the active Common key action"
)
t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)

local function try_tower(x: number, y: number): ()
    local tower = assert(t.remote_target_at(ai, x, y, "radio transceiver"), "the target tower is visible")
    t.remote_click(ai, x, y, tower)
    t.run_ticks(2)
end

t.remote_move(ai, "south")
t.run_seconds(0.5)
try_tower(5, 1)
assert(t.remote_target_at(ai, 5, 1, "encryption key") == nil, "an in-service tower keeps its keys")
try_tower(6, 1)
assert(t.remote_target_at(ai, 6, 1, "encryption key") == nil, "the shell cannot install a key at a distance")

t.remote_move(ai, "east")
t.run_seconds(1.1)
local closer_pilot = ui_controls.record(assert(panel_data(ai).pilot, "the panel refreshes the moving pilot"))
local closer_repair = ui_controls.record(assert(closer_pilot.repair, "the radio advisory stays pinned"))
assert(
    closer_repair.x == repair.x
        and closer_repair.y == repair.y
        and closer_repair.distance == 1
        and ui_controls.label_reference(closer_repair.status, "pack") == UNKEYED
        and ui_controls.label_reference(closer_repair.instruction, "pack") == APPLY_KEY
        and closer_repair.hand_action == "apply",
    "moving toward the assigned radio updates its distance without retargeting"
)
try_tower(6, first_y)
local spare = assert(
    t.remote_target_at(ai, 6, first_y, "encryption key"),
    "the displaced blank key returns to the assigned radio"
)
assert(t.remote(ai) ~= nil, "the physical repair leaves the shell under AI control")

t.run_seconds(1)
local repaired = assert(device_at(ai, 6, first_y), "the refreshed network keeps the repaired tower")
assert(repaired.alert == false and ui_controls.label_reference(repaired.status, "pack") == READY, "the Common key clears the former alert")
local remaining_y = if first_y == 1 then 3 else 1
local remaining_alert = assert(device_at(ai, 6, remaining_y), "the second unkeyed tower remains on the network")
assert(
    remaining_alert.alert == true and ui_controls.label_reference(remaining_alert.status, "pack") == UNKEYED,
    "repair leaves the second tower's alert live"
)
local after_repair = panel_data(ai)
local repaired_pilot = ui_controls.record(assert(after_repair.pilot, "the repaired shell remains under AI control"))
assert(repaired_pilot.repair == nil, "repair clears the pinned advisory despite the other radio fault")
local cleared = assert_cleared_reading(after_repair.cleared, ui_controls.text(repaired.mac), "repair")
local report_tick = ui_controls.number(cleared.report_tick)
t.ui_press(ai, "ai/device/" .. ui_controls.text(repaired.mac))
t.run_ticks(2)
local repaired_focus = focus(ai)
assert(ui_controls.text(repaired_focus.mac) == ui_controls.text(repaired.mac), "the repaired radio can be selected")
assert(repaired_focus.alert == false and ui_controls.label_reference(repaired_focus.status, "pack") == READY, "the selected readout refreshes to ready")

t.remote_click(ai, 6, first_y, spare)
t.run_ticks(2)
assert(t.remote_target_at(ai, 6, first_y, "encryption key") == nil, "the shell can pick up the displaced key")
try_tower(6, remaining_y)
assert(t.remote_target_at(ai, 6, remaining_y, "encryption key") == nil, "a blank key cannot refit a silent tower")

t.ui_press(ai, "ai/recall")
t.run_ticks(2)
local recalled = panel_data(ai)
local recalled_clear = assert_cleared_reading(recalled.cleared, ui_controls.text(cleared.mac), "recall")
assert(ui_controls.number(recalled_clear.report_tick) == report_tick, "recall retains the same radio fault occurrence identity")
local repaired_shells = ui_controls.rows(recalled.shells)
assert(#repaired_shells == 1, "the serviced Cyborg is available after recall")
local next_repair = ui_controls.record(assert(assert(repaired_shells[1]).repair, "the second radio is still silent"))
assert(
    next_repair.x == 6 and next_repair.y == remaining_y and next_repair.distance == 1
        and ui_controls.label_reference(next_repair.status, "pack") == UNKEYED
        and ui_controls.label_reference(next_repair.instruction, "pack") == FIT_KEY,
    "recall shows the remaining silent radio from the shell's new position"
)
assert(next_repair.hand_action == nil, "a parked shell cannot apply the displaced blank key")
t.ui_press(ai, "ai/tab/alerts")
t.run_ticks(2)
t.ui_press(ai, "ai/deploy/" .. shell_id)
t.run_ticks(2)
local wrong_key_pilot = ui_controls.record(assert(panel_data(ai).pilot, "the pilot is active for the remaining radio"))
local wrong_key_repair = ui_controls.record(assert(wrong_key_pilot.repair, "the remaining radio needs a Common key"))
assert(
    ui_controls.label_reference(wrong_key_repair.instruction, "pack") == FIT_KEY and wrong_key_repair.hand_action == nil,
    "an active blank key does not expose a radio repair action"
)

t.remote_drop(ai)
t.run_ticks(2)
assert(t.remote_target_at(ai, 5, 2, "encryption key") ~= nil, "the shell retained the blank key until dropped")
t.ui_press(ai, "ai/recall")
t.run_ticks(2)
t.ui_press(ai, "ai/tab/network")
t.run_seconds(45)
t.ui_press(ai, "ai/refresh")
t.run_ticks(2)
local expired = panel_data(ai)
assert(expired.cleared == nil, "the cleared reading expires after 45 seconds")
local live_radio = assert(device_at(ai, 6, first_y), "the repaired radio remains on the network after expiry")
assert(
    live_radio.alert == false and ui_controls.label_reference(live_radio.status, "pack") == READY,
    "the repaired radio remains valid after its reading expires"
)
local live_alert = assert(device_at(ai, 6, remaining_y), "the other radio remains on the network after expiry")
assert(
    live_alert.alert == true and ui_controls.label_reference(live_alert.status, "pack") == UNKEYED,
    "the other radio's unkeyed alert survives expiry"
)
