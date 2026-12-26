local ui_controls = require("@helpers/ui_controls")

local CHANNEL = "station_ai"
local AI_SUPPLY = { x = 2, y = 1 }
local TARGET_APN = { x = 12, y = 1 }
local ALARM = { x = 11, y = 2 }
local ACCESS_POINT = { x = 8, y = 2 }
local MASTER_READING = "lunatic/tfs:ui.station_ai.reading.power.master"
local MASTER_ON = "lunatic/tfs:ui.station_ai.value.on"
local MASTER_OFF = "lunatic/tfs:ui.station_ai.value.off"

t.world_file("core_controls.ron", 0, "space_station")
local ai = t.join("ai")
assert(assert(t.body(ai)).plan == "station_ai", "the selected AI job seats the station AI")
local crew = t.join("assistant")
assert(assert(t.body(crew)).plan == "human", "the assistant remains an ordinary crew member")
assert(t.ui(ai, CHANNEL) ~= nil, "the seated AI gets its private control panel")
assert(t.ui(crew, CHANNEL) == nil, "the ordinary crew member gets no AI panel")
t.run_seconds(3)

local function panel_data(player: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, CHANNEL), "the AI panel stays open"))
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

local function has_operation(focus: ui_controls.Record, id: string): boolean
    for _, operation in ui_controls.rows(focus.actions) do
        if operation.id == id then
            return true
        end
    end
    return false
end

local function focus_on(player: number, x: number, y: number): ui_controls.Record
    local device = assert(device_at(player, x, y), "the target is on the AI's network")
    t.ui_press(player, "ai/device/" .. ui_controls.text(device.mac))
    t.run_ticks(2)
    local focus = panel_data(player).focus
    assert(focus ~= nil, "selecting the target shows its current details")
    return ui_controls.record(focus)
end

local function master_is(player: number, expected: string): boolean
    local focus = ui_controls.record(assert(panel_data(player).focus))
    for _, detail in ui_controls.rows(focus.details) do
        if ui_controls.label_reference(detail, "pack") == MASTER_READING then
            return ui_controls.label_argument(detail, "state", "ref", "pack") == expected
        end
    end
    return false
end

local function shown_alarm(panel: ui_controls.Record): ui_controls.Record
    local data = panel.data
    if type(panel.script) == "table" then
        data = ui_controls.record(panel.script).data
    end
    return ui_controls.record(data)
end

local function open_alarm(): ui_controls.Record
    t.click(crew, ALARM.x, ALARM.y, assert(t.target_at(crew, ALARM.x, ALARM.y, "air_alarm")))
    t.run_ticks(2)
    return ui_controls.state(crew)
end

local local_alarm = open_alarm()
local locked_alarm = shown_alarm(local_alarm)
assert(
    locked_alarm.locked == true and locked_alarm.actions == nil and locked_alarm.limits == nil,
    "ordinary access leaves the alarm locked without controls"
)

t.ui_press(ai, "ai/tab/network")
t.run_ticks(2)
local apn_focus = focus_on(ai, TARGET_APN.x, TARGET_APN.y)
assert(has_operation(apn_focus, "power.open"), "the powered target APN can open its master")
assert(
    not has_operation(apn_focus, "power.close"),
    "the closed master has no duplicate close order"
)
assert(master_is(ai, MASTER_ON), "the AI reads the target APN's actual master state")
assert(assert(t.store_at(AI_SUPPLY.x, AI_SUPPLY.y)).master == true, "the separate AI supply is on")

t.ui_press(ai, "ai/do/power.open")
t.run_seconds(2)
local opened = assert(t.store_at(TARGET_APN.x, TARGET_APN.y))
assert(opened.master == false, "the remote order opens the target APN's physical master")
assert(
    device_at(ai, ALARM.x, ALARM.y) == nil,
    "the alarm goes offline when its supply opens"
)
assert(
    assert(t.store_at(AI_SUPPLY.x, AI_SUPPLY.y)).master == true,
    "the AI and router supply stays on"
)
assert(master_is(ai, MASTER_OFF), "the selected APN reports its open master")
apn_focus = ui_controls.record(assert(panel_data(ai).focus))
assert(has_operation(apn_focus, "power.close"), "the open master offers its matching close order")
assert(not has_operation(apn_focus, "power.open"), "the open master hides its duplicate open order")

t.ui_press(ai, "ai/do/power.close")
t.run_seconds(2)
local closed = assert(t.store_at(TARGET_APN.x, TARGET_APN.y))
assert(closed.master == true, "the remote close restores the target APN's master")
assert(
    device_at(ai, ALARM.x, ALARM.y) ~= nil,
    "the alarm returns to the directory on restored power"
)
assert(master_is(ai, MASTER_ON), "the AI reads the restored master state")
apn_focus = ui_controls.record(assert(panel_data(ai).focus))
assert(not has_operation(apn_focus, "power.close"), "the closed master hides its duplicate close order")

local alarm_focus = focus_on(ai, ALARM.x, ALARM.y)
assert(has_operation(alarm_focus, "alarm_trigger"), "a quiet alarm offers its trigger")
assert(not has_operation(alarm_focus, "alarm_reset"), "a quiet alarm does not offer reset")
assert(has_operation(alarm_focus, "mode_contaminated"), "the AI can select a normal safe mode")
assert(
    not has_operation(alarm_focus, "mode_flood"),
    "the AI cannot select the emag-only flood mode"
)
assert(
    not has_operation(alarm_focus, "mode_vent_siphon"),
    "the AI cannot select the emag-only vent siphon"
)

t.ui_press(ai, "ai/do/alarm_trigger")
t.run_seconds(1)
local_alarm = ui_controls.state(crew)
local alarm_data = shown_alarm(local_alarm)
assert(
    alarm_data.locked == true and alarm_data.manual_alarm == true,
    "the AI can trigger the still-locked alarm"
)
alarm_focus = ui_controls.record(assert(panel_data(ai).focus))
assert(has_operation(alarm_focus, "alarm_reset"), "a triggered alarm offers reset")
assert(
    not has_operation(alarm_focus, "alarm_trigger"),
    "a triggered alarm hides its duplicate trigger"
)

t.ui_press(ai, "ai/do/mode_contaminated")
t.run_seconds(1)
alarm_data = shown_alarm(ui_controls.state(crew))
assert(
    alarm_data.locked == true and alarm_data.mode == "contaminated",
    "the AI changes mode without unlocking the alarm"
)
alarm_focus = ui_controls.record(assert(panel_data(ai).focus))
assert(has_operation(alarm_focus, "mode_filtering"), "the normal filtering mode can be restored")
assert(
    not has_operation(alarm_focus, "mode_flood"),
    "the refreshed actions still exclude emag-only modes"
)
assert(
    not has_operation(alarm_focus, "mode_vent_siphon"),
    "the refreshed actions still exclude vent siphon"
)

t.ui_press(ai, "ai/do/mode_filtering")
t.run_seconds(1)
alarm_data = shown_alarm(ui_controls.state(crew))
assert(
    alarm_data.locked == true and alarm_data.mode == "filtering",
    "the safe mode change is reflected locally"
)
t.ui_press(ai, "ai/do/alarm_reset")
t.run_seconds(1)
alarm_data = shown_alarm(ui_controls.state(crew))
assert(
    alarm_data.locked == true and alarm_data.manual_alarm == false,
    "the AI resets the still-locked alarm"
)
alarm_focus = ui_controls.record(assert(panel_data(ai).focus))
assert(has_operation(alarm_focus, "alarm_trigger"), "a reset alarm offers trigger again")
assert(not has_operation(alarm_focus, "alarm_reset"), "a reset alarm hides the stale reset")

-- The AI panel can retain an old row for one event. Severing the AP branch
-- makes that stale order refuse while leaving the powered APN readable here.
focus_on(ai, TARGET_APN.x, TARGET_APN.y)
local branch = assert(t.structure_at(ACCESS_POINT.x, ACCESS_POINT.y)).entity
assert(t.destroy(branch) == nil, "the target branch is severed at its access point")
assert(t.structure_at(ACCESS_POINT.x, ACCESS_POINT.y) == nil, "the removed hub is already gone")
t.ui_press(ai, "ai/do/power.open")
t.run_seconds(2)
assert(
    assert(t.store_at(TARGET_APN.x, TARGET_APN.y)).master == true,
    "the stale route cannot switch the disconnected APN"
)
assert(
    assert(t.store_at(AI_SUPPLY.x, AI_SUPPLY.y)).master == true,
    "the AI's separate router supply remains powered"
)
assert(
    device_at(ai, TARGET_APN.x, TARGET_APN.y) == nil,
    "the disconnected APN leaves the AI directory"
)
assert(device_at(ai, ALARM.x, ALARM.y) == nil, "the disconnected alarm leaves the AI directory")
assert(t.ui(ai, CHANNEL) ~= nil, "the AI panel remains connected through its separate branch")
assert(#t.script_errors() == 0, "remote operations complete without script errors")
