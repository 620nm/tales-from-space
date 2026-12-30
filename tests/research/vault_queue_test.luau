-- Competing operations share one physical lift. The head settles against live stock.
local vault = require("@helpers/vault")
local click, feed, press = vault.click, vault.feed, vault.press
local view, close, open = vault.view, vault.close, vault.open
local totals, stroke = vault.totals, vault.stroke

-- A print submitted during the first import must not take the remaining 24 pledged
-- sheets. The lathe reserves five locally and queues a seven-sheet delivery.
local early = vault.start()
feed(early, 6, "department_lathe")
open(early, 6, 6, "department_lathe")
press(early, "/eject/metal")
press(early, "/fabricate/part_replacer")
assert(view(early).queued == 2, "print waits behind its own deposit")
t.run_seconds(12)
assert(t.item_at(6, 6, "part_replacer") == nil, "the promised metal left before fabrication")
totals(view(early), 5, 24, 0)
t.run_seconds(12)
assert(t.item_at(6, 6, "part_replacer") ~= nil, "the seven-sheet shortfall arrived")
totals(view(early), 0, 17, 0)
assert(view(early).notice == nil, "finished jobs clear the working notice")
assert(#t.script_errors() == 0)

-- Both lathes take a stack and hold five. Four batches leave five on
-- either side. The last ten must come from two lockboxes in one trip.
local split = vault.start()
feed(split, 6, "department_lathe")
feed(split, 8, "protolathe", 7)
t.run_seconds(22)
totals(open(split, 7, 6, "protolathe"), 5, 25, 25)
for _ = 1, 5 do
    press(split, "/batch/metal")
    t.run_seconds(0.6)
end
assert(view(split).queued == 5, "all five batches are queued")
t.run_seconds(42)
totals(view(split), 45, 5, 5)
t.run_seconds(13)
totals(view(split), 55, 0, 0)
assert(view(split).queued == 0 and #t.script_errors() == 0, "the last trip settled both legs")

-- Hand ejection can reduce a pending offer, but only Send All may take the reserve.
local reduced = vault.start()
feed(reduced, 6, "department_lathe")
open(reduced, 6, 6, "department_lathe")
press(reduced, "/eject/metal")
t.run_seconds(11)
totals(view(reduced), 5, 24, 0)
press(reduced, "/send/metal")
t.run_seconds(11)
totals(view(reduced), 0, 24, 5)
assert(#t.script_errors() == 0)

-- An operator who loses access during the last few ticks of a design's
-- export must leave the order's ingredients in the bank.
local departed = vault.start()
local lift = assert(t.target_at(departed, 7, 3, "matter_conveyor"))
feed(departed, 6, "department_lathe")
t.run_seconds(10)
open(departed, 6, 6, "department_lathe")
press(departed, "/fabricate/part_replacer")
stroke(lift, "fetch_left_metal", 3.8)
local export = assert(t.rig_play(lift))
t.run_ticks(export.end_tick - t.now() - 3)
t.unequip(departed, "id")
t.tick()
t.drop(departed)
t.run_seconds(2)
assert(t.item_at(6, 6, "part_replacer") == nil)
click(departed, 7, 5, "id_engineering")
t.equip(departed)
t.run_ticks(3)
totals(open(departed, 6, 6, "department_lathe"), 5, 25, 0)
assert(view(departed).queued == 0 and #t.script_errors() == 0, "authorization failed before delivery")

-- A later withdrawal changes the preferred bank during a valid fetch.
-- The original request still has enough material on the other side.
local concurrent = vault.start()
local elevator = assert(t.target_at(concurrent, 7, 3, "matter_conveyor"))
feed(concurrent, 6, "department_lathe")
feed(concurrent, 8, "recycler")
t.run_seconds(21)
totals(open(concurrent, 6, 6, "department_lathe"), 5, 25, 30)
press(concurrent, "/batch/metal")
for _ = 1, 7 * t.tick_hz() do
    if t.rig_play(elevator) then
        break
    end
    t.tick()
end
assert(assert(t.rig_play(elevator)).state == "fetch_right_metal")
close(concurrent)
t.move(concurrent, "north")
t.run_seconds(0.3)
open(concurrent, 8, 3, "matter_lockbox")
press(concurrent, "/empty/metal")
assert(view(concurrent).used == 0, "east emptied while the lift was moving")
t.run_seconds(5)
close(concurrent)
t.move(concurrent, "south")
t.run_seconds(0.3)
totals(open(concurrent, 6, 6, "department_lathe"), 15, 15, 0)
assert(view(concurrent).queued == 0 and #t.script_errors() == 0, "the request stayed at the head")

-- Ejecting a deposit cancels the offer. An earlier request that arrives
-- afterward stays local even though it takes the lathe above the reserve.
local withdrawn = vault.start()
feed(withdrawn, 8, "recycler")
t.run_seconds(10)
open(withdrawn, 6, 6, "department_lathe")
press(withdrawn, "/batch/metal")
close(withdrawn)
feed(withdrawn, 6, "department_lathe")
open(withdrawn, 6, 6, "department_lathe")
assert(view(withdrawn).queued == 2, "delivery followed by an automatic deposit")
press(withdrawn, "/empty/metal")
t.run_seconds(23)
totals(view(withdrawn), 10, 20, 0)
assert(view(withdrawn).queued == 0 and #t.script_errors() == 0, "the withdrawn offer stays canceled")

-- Send All includes the whole reserve after an earlier offer shrinks.
local manual = vault.start()
feed(manual, 6, "department_lathe")
open(manual, 6, 6, "department_lathe")
press(manual, "/eject/metal")
press(manual, "/send/metal")
t.run_seconds(22)
totals(view(manual), 0, 24, 5)
assert(#t.script_errors() == 0)

-- Ejected sheets lose their place. If the same stack is put back it
-- belongs behind any intake that arrived in between, even at the same lathe.
local replaced = vault.start()
feed(replaced, 6, "department_lathe")
open(replaced, 6, 6, "department_lathe")
press(replaced, "/empty/metal")
assert(view(replaced).queued == 0, "ejection cancels the claim before the first charge")
close(replaced)
feed(replaced, 8, "recycler")
click(replaced, 6, 6, "metal")
assert(t.hands(replaced).held == "metal", "collected the ejected stack")
click(replaced, 6, 6, "department_lathe")
assert(open(replaced, 6, 6, "department_lathe").queued == 2)
t.run_seconds(11)
totals(view(replaced), 30, 30, 0)
t.run_seconds(11)
totals(view(replaced), 5, 30, 25)
assert(view(replaced).queued == 0 and #t.script_errors() == 0)
