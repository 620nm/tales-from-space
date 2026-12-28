-- Two independent alarm networks share one programmable firelock group.
local laptop = require("@helpers/laptop")
local power = require("@helpers/power")
local ui = require("@helpers/ui_controls")

local LEFT_ALARM_X = 2
local RIGHT_ALARM_X = 9
local FIRELOCK_X = 6
local STOCK_FIRELOCK_X = 7
local Y = 1

local function door(x: number): SpecDoorState
    return assert(t.door_at(x, Y))
end

local function open_group(): boolean
    local custom = door(FIRELOCK_X)
    local stock = door(STOCK_FIRELOCK_X)
    return custom.open and stock.open and not custom.latches.alarm and not stock.latches.alarm
end

local function sealed_group(): boolean
    local custom = door(FIRELOCK_X)
    local stock = door(STOCK_FIRELOCK_X)
    return not custom.open and not stock.open and not custom.moving and not stock.moving
        and custom.latches.alarm and stock.latches.alarm
end

local function danger(x: number): unknown
    local alarm = assert(t.structure_at(x, Y), "an alarm stands on this network")
    return ui.record(alarm.fields["lunatic/tfs:air_alarm_status"]).danger
end

local function panel(player: number, x: number): ()
    t.click(player, x, Y, assert(t.target_at(player, x, Y, "air_alarm")))
    t.run_ticks(2)
    ui.details(player)
end

local function threshold(player: number, value: string): ()
    ui.script_input(player, "set_threshold", "pressure " .. value)
    t.run_seconds(4)
end

-- Allow the next two-second sweep and the motor stroke. Sample before
-- the siren repeats so a second source cannot hide in the count.
local function raise_hazard(player: number): ()
    threshold(player, "warning_min 110")
    ui.script_input(player, "set_threshold", "pressure hazard_min 105")
    for _ = 1, 4 * t.tick_hz() do
        t.run_ticks(1)
        if sealed_group() then
            return
        end
    end
end

local function reset(player: number): ()
    ui.script_input(player, "reset_threshold", "pressure")
    t.run_seconds(5)
end

local function operations(): number
    return #t.ledger_rows("DoorOperation")
end

local function sirens(player: number): number
    local count = 0
    for _, sound in t.sounds(player) do
        if sound:find("fire_alarm_", 1, true) then
            count += 1
        end
    end
    return count
end

t.world_file("firelock_networks.ron", 0)
t.set_environment({ sink_k = 293.15, insolation = 0 })
t.set_round_flag("lunatic/tfs:breathing", false)
local left = t.join("engineer")
local right = t.join("captain")
local mechanic = t.join("assistant")
t.run_seconds(8)

assert(door(FIRELOCK_X).powered and door(STOCK_FIRELOCK_X).powered, "both leaves have independent motor power")
assert(open_group(), "both clear cards remember their own network before the programs open")
local startup_orders = operations()
assert(startup_orders == 2, "the memory probe closes while seeding both cards, then opens once")
assert(danger(LEFT_ALARM_X) == "none" and danger(RIGHT_ALARM_X) == "none", "each hub begins with a clear alarm")
panel(left, LEFT_ALARM_X)
panel(right, RIGHT_ALARM_X)

t.sounds(right)
raise_hazard(left)
assert(danger(LEFT_ALARM_X) == "hazard" and danger(RIGHT_ALARM_X) == "none", "side A alone reports a hazard")
assert(sealed_group(), "a hazard on either side closes both leaves in the group")
assert(sirens(right) == 1, "one shared group sounds one siren for the first hazard")
local closed = operations()
assert(closed == startup_orders + 2, "the stock and programmable leaves each receive one close")

threshold(right, "warning_min 110")
assert(danger(RIGHT_ALARM_X) == "warning" and operations() == closed, "a warning on side B does not order a motor")

-- Clear side A and raise side B to danger before the same tick is drained.
-- The group must not take an open order between two adjacent hazards.
ui.script_input(left, "reset_threshold", "pressure")
ui.script_input(right, "set_threshold", "pressure hazard_min 105")
t.run_seconds(4)
assert(danger(LEFT_ALARM_X) == "none" and danger(RIGHT_ALARM_X) == "hazard", "the hazard changes sides")
assert(sealed_group() and operations() == closed, "a same-tick hazard handoff does not fight either motor")

-- The operator explicitly drops just one of the two Side B cards. Its
-- door now obeys the clear Side A. Its neighbor is still on both networks.
laptop.ready(mechanic, 10, 1)
assert(laptop.connect(mechanic, 10, 2, "access_point"), "a laptop reaches the right hub")
laptop.unlock(mechanic)
t.run_ticks(2)
local cards: { string } = {}
for _, row in ui.pressable(laptop.ui(mechanic), "link_drop") do
    local subject = ui.record(row.subject)
    if subject.interface ~= nil then
        local slot = ui.record(subject.interface)
        assert(slot.name == "Side B" and subject.sprite == "network_card", "the hub names the card on its own side")
        cards[#cards + 1] = ui.text(row.option)
    end
end
assert(#cards == 2 and cards[1] ~= cards[2], "each boundary exposes its own card address")
laptop.toggle(mechanic, "link_drop", cards[1])
t.run_seconds(5)
assert(door(FIRELOCK_X).open ~= door(STOCK_FIRELOCK_X).open and operations() == closed + 1,
    "only the explicitly disconnected leaf releases")
laptop.toggle(mechanic, "link_join", cards[1])
t.run_seconds(5)
assert(sealed_group() and operations() == closed + 2, "rejoining that card sees the still-active hazard")
laptop.close(mechanic)
closed = operations()

reset(right)
assert(open_group(), "clearing the last configured hazard releases both leaves")
local clear_operations = operations()
assert(clear_operations == closed + 2, "each leaf receives one open after the last hazard clears")

-- Lose one configured network while the other side is alarming. Its absence
-- is unknown, so clearing the live alarm cannot turn it into a release.
t.sounds(right)
raise_hazard(left)
assert(sealed_group(), "side A closes both leaves again")
assert(sirens(right) == 1, "one new group hazard produces one siren")
local sealed_operations = operations()
assert(sealed_operations == clear_operations + 2, "each leaf receives one close")
power.cut({ { 12, 2 } }, { { 11, 2 } })
t.run_seconds(5)
assert(assert(t.structure_at(RIGHT_ALARM_X, Y)).sprite == "air_alarm_n", "side B's alarm is dark during its network outage")
assert(door(FIRELOCK_X).powered and door(STOCK_FIRELOCK_X).powered and sealed_group() and operations() == sealed_operations,
    "the outage preserves both seals without another close")
reset(left)
assert(danger(LEFT_ALARM_X) == "none" and sealed_group() and operations() == sealed_operations,
    "a clear from the surviving network cannot release either leaf past a lost configured side")

t.set_store_charge(11, 2, 1)
power.pass()
power.pass()
t.run_seconds(5)
assert(open_group() and operations() == sealed_operations + 2, "restoring side B releases both leaves once")
assert(#t.ledger_rows("disl_fault") == 0 and #t.script_errors() == 0, "both firelock programs and both alarm programs run cleanly")
