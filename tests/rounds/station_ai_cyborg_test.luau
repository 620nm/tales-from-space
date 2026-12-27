local ui_controls = require("@helpers/ui_controls")

-- The map supplies the rooted network and hardwired light branch; deployment,
-- pickup, repair and recall use the AI's rendered controls and remote input.
local CHANNEL = "station_ai"
local BROKEN_LIGHT = "lunatic/tfs:ui.station_ai.light.socket.broken"
local REPLACE_TUBE = "lunatic/tfs:ui.station_ai.repair.replace_tube"
local APPLY_REPLACER = "lunatic/tfs:ui.station_ai.repair.apply_replacer"
type HandAction = "apply" | "lift_bin"

local function station_data(player: number): ui_controls.Record
    local state = ui_controls.record(assert(t.ui(player, CHANNEL), "station AI panel is open"))
    return ui_controls.record(state.data)
end

local function body_stays_at(x: number, y: number, id: number): boolean
    for _, body in t.bodies_at(x, y) do
        if body.id == id then
            return true
        end
    end
    return false
end

local function light_row(player: number): ui_controls.Record?
    for _, device in ui_controls.rows(station_data(player).devices) do
        if device.name == "light fixture" and device.x == 5 and device.y == 1 then
            return device
        end
    end
    return nil
end

local function light_alert(player: number): boolean?
    local device = light_row(player)
    return if device == nil then nil else device.alert == true
end

t.world_file("relay_workshop.ron", 0, "space_station")
local ai = t.join("ai")
t.run_seconds(3)

local core_id = t.body_id(ai)
assert(body_stays_at(3, 1, core_id), "AI core is seated on the primary access point")
local online = station_data(ai)
assert(online.online == true, "AI sees its live router")
assert(online.cleared == nil, "the panel starts without a cleared fault")
local shells = ui_controls.rows(online.shells)
assert(#shells == 1, "AI sees the one commissioned shell on its network")
local shell = assert(shells[1], "the commissioned shell row is present")
local shell_id = ui_controls.text(shell.id)
local repair = ui_controls.record(assert(shell.repair, "the available shell previews nearby work"))
assert(
    repair.name == "light fixture"
        and repair.x == 5
        and repair.y == 1
        and repair.z == 0
        and repair.distance == 1
        and ui_controls.label_reference(repair.status, "pack") == BROKEN_LIGHT
        and ui_controls.label_reference(repair.instruction, "pack") == REPLACE_TUBE,
    "the shell previews the broken light one tile away on its deck"
)
assert(repair.hand_action == nil, "a parked shell does not expose a hand action")
assert(
    ui_controls.number(shell.x) == 4 and ui_controls.number(shell.y) == 1,
    "the paired access point commissions the shell on its own tile"
)
local broken_light = assert(t.structure_at(5, 1), "the nearby light is present")
assert(broken_light.state == "broken", "the nearby light starts broken")
assert(light_alert(ai) == true, "the AI's network status flags the broken light")

t.ui_press(ai, "ai/deploy/" .. shell_id)
t.run_ticks(2)
assert(t.remote(ai) ~= nil, "the AI deploys through the ordinary panel")
local piloting = station_data(ai)
local pilot = ui_controls.record(assert(piloting.pilot, "the panel names the active shell"))
assert(pilot.id == shell_id, "the rendered pilot is the commissioned shell")
local pilot_repair = ui_controls.record(assert(pilot.repair, "deployment keeps its repair advisory"))
assert(
    pilot_repair.name == repair.name
        and pilot_repair.x == repair.x
        and pilot_repair.y == repair.y
        and pilot_repair.z == repair.z
        and pilot_repair.distance == repair.distance
        and ui_controls.label_reference(pilot_repair.status, "pack") == BROKEN_LIGHT
        and ui_controls.label_reference(pilot_repair.instruction, "pack") == REPLACE_TUBE,
    "deployment preserves the previewed broken light and tube replacement instruction"
)
assert(pilot_repair.hand_action == nil, "an empty active hand cannot apply the light repair")
assert(
    body_stays_at(3, 1, core_id),
    "remote deployment leaves the AI core seated on its access point"
)

local replacer = assert(
    t.remote_target_at(ai, 4, 2, "light replacer"),
    "floor light replacer is in reach"
)
t.remote_click(ai, 4, 2, replacer)
t.run_seconds(1)
assert(t.remote_target_at(ai, 4, 2, "light replacer") == nil, "the Cyborg picks up the floor tool")
local function assert_replacer_step(instruction: string, hand_action: HandAction?): ()
    local active = ui_controls.record(assert(station_data(ai).pilot, "fresh panel still shows the pilot"))
    local job = ui_controls.record(assert(active.repair, "the held tool keeps the pinned repair"))
    assert(
        ui_controls.label_reference(job.instruction, "pack") == instruction and job.hand_action == hand_action,
        "the pilot's repair step follows the replacer's active hand for " .. instruction
    )
end

assert_replacer_step(APPLY_REPLACER, "apply")
t.remote_drop(ai)
t.run_seconds(1)
assert_replacer_step(REPLACE_TUBE, nil)
local dropped = assert(t.remote_target_at(ai, 4, 1, "light replacer"), "the shell dropped the light replacer")
t.remote_click(ai, 4, 1, dropped)
t.run_seconds(1)
assert_replacer_step(APPLY_REPLACER, "apply")
t.ui_press(ai, "ai/recall")
t.run_ticks(2)
local parked = assert(ui_controls.rows(station_data(ai).shells)[1], "available shell after recall")
local preview = ui_controls.record(assert(parked.repair, "unfinished job remains in the preview"))
assert(
    ui_controls.label_reference(preview.instruction, "pack") == REPLACE_TUBE and preview.hand_action == nil,
    "a parked shell shows the task without exposing its hands"
)
t.ui_press(ai, "ai/deploy/" .. shell_id)
t.run_ticks(2)
assert_replacer_step(APPLY_REPLACER, "apply")

local light = assert(t.remote_target_at(ai, 5, 1, "light"), "broken light is in reach")
t.remote_click(ai, 5, 1, light)
t.run_ticks(2)
local repaired_light = assert(t.light_at(5, 1), "light remains present after repair")
assert(repaired_light.enabled, "the held replacer repairs the real light")
assert(t.remote(ai) ~= nil, "repair leaves the Cyborg under AI control")
t.run_seconds(1)
local refreshed = station_data(ai)
local refreshed_pilot = ui_controls.record(assert(refreshed.pilot, "fresh panel still shows the pilot"))
assert(refreshed_pilot.id == shell_id, "fresh status retains the deployed shell")
assert(refreshed_pilot.repair == nil, "repair clears the pilot advisory")
assert(refreshed.faults == 0 and light_alert(ai) == nil, "the fixed light has left the alerts tab")
local cleared_light = ui_controls.record(assert(refreshed.cleared, "the fixed light has a cleared status row"))
assert(
    cleared_light.name == "light fixture"
        and ui_controls.number(cleared_light.x) == 5
        and ui_controls.number(cleared_light.y) == 1,
    "the cleared row names the repaired light at its tile"
)
assert(
    ui_controls.label_reference(cleared_light.status, "pack") == "lunatic/tfs:ui.station_ai.light.on"
        and cleared_light.alert == false,
    "the cleared row reports the light's current working status"
)
assert(
    ui_controls.label_reference(cleared_light.previous, "pack") == BROKEN_LIGHT,
    "the cleared row preserves the light's most recent faulty status"
)
local report_tick = ui_controls.number(cleared_light.report_tick)
assert(report_tick >= 0 and report_tick % 1 == 0, "the cleared repairable fault has a nonnegative integer occurrence tick")
t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)
local network_light = assert(light_row(ai), "the repaired light remains on the live network")
assert(light_alert(ai) == false, "fresh network status clears the repaired light")
assert(
    ui_controls.text(network_light.mac) == ui_controls.text(cleared_light.mac)
        and ui_controls.number(network_light.x) == ui_controls.number(cleared_light.x)
        and ui_controls.number(network_light.y) == ui_controls.number(cleared_light.y)
        and ui_controls.number(network_light.z) == ui_controls.number(cleared_light.z),
    "the cleared row matches the repaired fixture's live network identity and coordinates"
)
assert(network_light.report_tick == nil, "a live device row does not expose a cleared occurrence tick")
t.ui_press(ai, "ai/refresh")
t.run_ticks(2)
local refreshed_clear = ui_controls.record(assert(station_data(ai).cleared, "refresh retains the cleared repair row"))
assert(ui_controls.number(refreshed_clear.report_tick) == report_tick, "refresh retains this repair occurrence identity")

t.ui_press(ai, "ai/toggle")
t.run_ticks(2)
local minimized = station_data(ai)
assert(minimized.minimized == true, "the AI panel can minimize while retaining its repair notice")
local minimized_clear = ui_controls.record(assert(minimized.cleared, "minimize retains the cleared repair row"))
assert(ui_controls.number(minimized_clear.report_tick) == report_tick, "minimize retains this repair occurrence identity")
t.ui_press(ai, "ai/toggle")
t.run_ticks(2)
local restored_clear = ui_controls.record(assert(station_data(ai).cleared, "restore retains the cleared repair row"))
assert(ui_controls.number(restored_clear.report_tick) == report_tick, "restore retains this repair occurrence identity")

t.ui_press(ai, "ai/recall")
t.run_ticks(2)
assert(t.remote(ai) == nil, "the AI recalls through the ordinary panel")
local recalled = station_data(ai)
assert(recalled.pilot == nil, "the panel clears its pilot after recall")
local recalled_light = ui_controls.record(assert(recalled.cleared, "recall retains the repaired light's status row"))
assert(
    ui_controls.label_reference(recalled_light.previous, "pack") == BROKEN_LIGHT
        and ui_controls.label_reference(recalled_light.status, "pack") == "lunatic/tfs:ui.station_ai.light.on"
        and recalled_light.alert == false,
    "recall keeps the same repaired light's prior fault and current healthy status"
)
assert(ui_controls.number(recalled_light.report_tick) == report_tick, "recall retains this repair occurrence identity")
assert(
    ui_controls.text(recalled_light.mac) == ui_controls.text(cleared_light.mac)
        and ui_controls.number(recalled_light.x) == ui_controls.number(cleared_light.x)
        and ui_controls.number(recalled_light.y) == ui_controls.number(cleared_light.y)
        and ui_controls.number(recalled_light.z) == ui_controls.number(cleared_light.z),
    "recall preserves the cleared reading for the same network device"
)
assert(body_stays_at(3, 1, core_id), "recall keeps the AI core at the station access point")
assert(t.body_id(ai) == core_id, "recall preserves the AI body's identity")
local available = ui_controls.rows(recalled.shells)
assert(#available == 1, "recall leaves one shell available")
local recalled_shell = assert(available[1], "the recalled shell row is present")
assert(
    ui_controls.text(recalled_shell.id) == shell_id,
    "the same shell remains available after recall"
)
assert(recalled_shell.repair == nil, "recall shows no repair after the light was fixed")

local address: string? = nil
for _, device in ui_controls.rows(recalled.devices) do
    if device.x == 5 and device.y == 1 then
        address = ui_controls.text(device.mac)
    end
end
t.ui_press(ai, "ai/device/" .. assert(address, "the repaired light has a network address"))
t.run_ticks(2)
t.ui_press(ai, "ai/do/light.toggle")
t.run_ticks(2)
assert(not assert(t.light_at(5, 1)).enabled, "the core switches a serviced light over the network")
assert(assert(t.structure_at(5, 1)).state == "off", "a light switched off wears its dark tube")
t.ui_press(ai, "ai/do/light.toggle")
t.run_ticks(2)
assert(assert(t.light_at(5, 1)).enabled, "the switch restores the repaired light")
assert(assert(t.structure_at(5, 1)).state == "on", "a light switched on wears its lit tube")

t.ui_press(ai, "ai/tab/alerts")
t.run_seconds(2)
t.ui_press(ai, "ai/patrol/" .. shell_id)
t.run_ticks(2)
assert(t.remote(ai) ~= nil, "the AI can redeploy a released shell")
local shell_access_point = assert(t.structure_at(4, 1), "the shell's paired access point is still installed")
assert(t.destroy(shell_access_point.entity) == nil, "the shell's paired access point is physically removed")
t.run_ticks(1)
assert(t.remote(ai) == nil, "paired access point removal revokes the shell before further input")
t.run_seconds(1)
local detached = station_data(ai)
assert(detached.pilot == nil, "the panel clears a lost pilot")
assert(#ui_controls.rows(detached.shells) == 0, "a disconnected shell cannot be redeployed")
assert(t.body_id(ai) == core_id, "loss returns the player to the original core")
assert(t.destroy(broken_light.entity) == nil, "the repaired fixture is physically removed")
t.run_seconds(2)
local fixture_removed = station_data(ai)
assert(fixture_removed.cleared == nil, "device loss removes the stale cleared row")
assert(fixture_removed.online == true, "device loss leaves the AI access point online")
assert(body_stays_at(3, 1, core_id) and t.body_id(ai) == core_id, "device loss leaves the AI core in place")
