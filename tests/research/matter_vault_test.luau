-- The shipped workshop, driven from the builder's hands and rendered panels.
local clock = require("@helpers/clock")
local power_window = require("@helpers/power_window")

local CHANNEL = "matter_vault"

local vault = require("@helpers/vault")
local click, feed, press = vault.click, vault.feed, vault.press
local view, close, open = vault.view, vault.close, vault.open
local totals, stroke = vault.totals, vault.stroke
local metal = vault.metal

local function disassemble(player: number, x: number, y: number, machine: string): ()
    close(player)
    for _, tool in { "screwdriver", "crowbar" } do
        t.take_from(player, "belt", assert(table.find(t.stored(player, "belt"), tool)))
        t.tick()
        assert(t.hands(player).held == tool, tool .. " from the engineer's belt")
        click(player, x, y, machine)
        t.store(player, "belt")
        t.tick()
    end
    local frame = assert(t.structure_at(x, y), "machine leaves a frame")
    assert(frame.id == "machine_frame" and frame.state == "boarded", machine .. " comes apart")
end

local function recovered(player: number, x: number, y: number, count: number): number
    local stacks = 0
    for _, id in t.items_at(x, y) do
        if id == "metal" then
            stacks += 1
        end
    end
    assert(stacks == 1, `one stack at ({x}, {y})`)
    local sheets = t.stack_count(assert(t.target_at(player, x, y, "metal"), "loose sheets visible"))
    assert(sheets == count, `expected {count} sheets at ({x}, {y}), saw {sheets}`)
    return sheets
end

-- Two requests before the first charge finishes. The first has a five-sheet
-- reserve and wins the tie. The second must see the first deposit on the west.
local builder = vault.start()
local lift = assert(t.target_at(builder, 7, 3, "matter_conveyor"), "conveyor across the aisle")
local outlet = assert(t.outlet_at(7, 4), "outlet in the aisle")
assert(outlet.powered and outlet.links.l1 == "linked", "one wire carries power and the device network")
assert(assert(t.structure_at(7, 3)).state == "idle", "powered conveyor with room to store sheets")
local joins = t.overlays(lift)
assert(table.find(joins, "matter_conveyor_join_left") and table.find(joins, "matter_conveyor_join_right"))
for x, tag in { [5] = "end_left", [6] = "inner_left", [8] = "inner_right", [9] = "end_right" } do
    local box = assert(t.target_at(builder, x, 3, "matter_lockbox"))
    assert(table.find(t.overlays(box), "matter_lockbox_" .. tag), "tower join " .. tag)
end
feed(builder, 6, "department_lathe")
feed(builder, 8, "recycler")
assert(open(builder, 8, 6, "recycler").queued == 2, "both imports are in the queue")
local arrival = stroke(lift, "import_metal", 1.1)
local west = stroke(lift, "store_left_metal", 3.8)
assert(west.start == arrival.end_tick, "the belt starts when the sheets materialize")
local first = open(builder, 6, 6, "department_lathe")
totals(first, 5, 25, 0)
assert(first.queued == 1, "the recycler is still waiting")
local second = stroke(lift, "import_metal", 1.1)
local recharge = second.start - west.end_tick
local full = clock.deadline_ticks(6)
assert(recharge >= full and recharge <= full + 1, `six seconds between jobs, saw {recharge} ticks`)
stroke(lift, "store_right_metal", 3.8)
local recycled = open(builder, 8, 6, "recycler")
totals(recycled, 0, 25, 30)
assert(recycled.queued == 0, "the recycler sent every sheet")

-- Request through both lathe interfaces. The fuller side changes after the first batch.
totals(open(builder, 7, 6, "protolathe"), 0, 25, 30)
press(builder, "/batch/metal")
stroke(lift, "fetch_right_metal", 3.8)
stroke(lift, "export_metal", 1.1)
press(builder, "/refresh")
totals(view(builder), 10, 25, 20)
press(builder, "/empty/metal")
local loose = recovered(builder, 7, 6, 10)
totals(view(builder), 0, 25, 20)
totals(open(builder, 6, 6, "department_lathe"), 5, 25, 20)
press(builder, "/batch/metal")
stroke(lift, "fetch_left_metal", 3.8)
stroke(lift, "export_metal", 1.1)
press(builder, "/refresh")
totals(view(builder), 15, 15, 20)

-- Recover the balance by hand. Both sorts of loaded machine must release
-- exactly their own stock when the engineer takes them apart.
disassemble(builder, 6, 6, "department_lathe")
loose += recovered(builder, 6, 6, 15)
t.move(builder, "north")
t.run_seconds(0.3)
assert(metal(open(builder, 6, 3, "matter_lockbox")).local_count == 15, "inner west tower holds the rest")
press(builder, "/empty/metal")
loose += recovered(builder, 6, 3, 15)
disassemble(builder, 8, 3, "matter_lockbox")
loose += recovered(builder, 8, 3, 20)
assert(loose == 60, "both thirty-sheet stacks returned in full")
local empty = open(builder, 7, 3, "matter_conveyor")
assert(empty.left == 0 and empty.right == 0 and empty.queued == 0, "the conveyor has no stock left to deliver")
assert(empty.capacity == 200, "the gap cuts off the outer east tower")
disassemble(builder, 6, 3, "matter_lockbox")
t.run_seconds(2.5)
assert(assert(t.structure_at(7, 3)).state == "disconnected", "a gap on both sides disconnects the lift")
assert(open(builder, 7, 3, "matter_conveyor").capacity == 0, "neither distant tower is reachable")
close(builder)
for step = 1, 6 do
    t.move(builder, if step <= 4 then "west" else "north")
    t.run_seconds(0.3)
end
click(builder, 2, 1, "apn")
power_window.toggle(builder, "gates_master")
t.run_seconds(4)
assert(not assert(t.outlet_at(7, 4)).powered, "the builder opened the main breaker")
assert(assert(t.structure_at(7, 3)).state == "closed", "unpowered shutters close")
assert(#t.script_errors() == 0, "the workshop round trip ran without script errors")

-- A local print spends two sheets. The next design needs nine more than
-- remain, so it must wait for delivery before the new tool can appear.
local engineer = vault.start()
local drive = assert(t.target_at(engineer, 7, 3, "matter_conveyor"))
feed(engineer, 6, "department_lathe")
stroke(drive, "import_metal", 1.1)
stroke(drive, "store_left_metal", 3.8)
totals(open(engineer, 6, 6, "department_lathe"), 5, 25, 0)
press(engineer, "/fabricate/wrench")
t.unequip(engineer, "id")
t.tick()
t.drop(engineer)
t.run_seconds(1.5)
assert(t.item_at(6, 6, "wrench") == nil, "losing access during a print stops the lathe")
click(engineer, 7, 5, "id_engineering")
t.equip(engineer)
t.run_ticks(3)
totals(open(engineer, 6, 6, "department_lathe"), 5, 25, 0)
press(engineer, "/fabricate/wrench")
t.run_seconds(1.5)
assert(t.item_at(6, 6, "wrench") ~= nil, "engineering key and ID allow the wrench")
totals(view(engineer), 3, 25, 0)
press(engineer, "/fabricate/part_replacer")
stroke(drive, "fetch_left_metal", 3.8)
assert(t.item_at(6, 6, "part_replacer") == nil, "no tool before delivery")
stroke(drive, "export_metal", 1.1)
t.run_seconds(1.5)
assert(t.item_at(6, 6, "part_replacer") ~= nil, "the pending print resumes after delivery")
totals(view(engineer), 0, 16, 0)
assert(#t.script_errors() == 0, "no script errors while fabricating")

-- The same bench admits other jobs. A valid medical ID grants no engineering rights.
t.world_file("matter_vault.ron", 0, "space_station")
local medic = t.join("medic")
t.run_seconds(2.25)
assert(t.worn(medic).id == "id_medical", "the medic has a different department's ID")
click(medic, 6, 5, "metal")
click(medic, 6, 6, "department_lathe")
assert(t.hands(medic).held == "metal", "the wrong department cannot feed the lathe")
t.drop(medic)
t.run_ticks(3)
recovered(medic, 7, 5, 30)
click(medic, 6, 6, "department_lathe")
assert(t.ui(medic, CHANNEL) == nil, "the engineering controls stay locked")
assert(open(medic, 8, 6, "recycler").queued == 0, "denied intake submits no transfer")
assert(#t.script_errors() == 0, "the denied load is a normal refusal")
