-- PENDING, P123.149: runs once a ship flies on a map of its own. Rename it to
-- `_test.luau` then. A sale, a wound's blood and a closed chamber that begin
-- before the launch all finish aboard.
local bench = require("@helpers/shuttle_bench")
local ui_controls = require("@helpers/ui_controls")
local FORENSICS = "lunatic/tfs:deck_blood_forensics"

local buyer = bench.world("b", 9, 13)
local caller, attacker, victim = t.join(), t.join(), t.join()
bench.stand(caller, 8, 19)

-- Power aboard: a cable over bare plating, a generator and an outlet.
for x = 7, 9 do
    assert(t.set_composition(x, 30, "plating", 0))
end
bench.stand(buyer, 8, 29)
t.give(buyer, "cable_coil")
for _ = 1, 2 do
    t.use_self(buyer)
    t.run_ticks(2)
end
for x = 7, 9 do
    t.click_tile(buyer, x, 30, -14, 14)
    t.run_seconds(1.5)
end
t.drop(buyer)
bench.aboard("structure", "generator", 7, 30)
bench.aboard("structure", "utility_outlet_port", 8, 30)
bench.aboard("machine", "vendor", 9, 29)
local chamber = bench.aboard("structure", "cadaver_chamber", 7, 28)
bench.aboard("item", "headset", 7, 28)
t.run_seconds(2)

t.click(buyer, 7, 28, assert(t.target_at(buyer, 7, 28, "cadaver_chamber")))
t.run_ticks(2)
t.click(buyer, 9, 29, assert(t.target_at(buyer, 9, 29, "vendor")))
t.run_ticks(2)
bench.stand(attacker, 5, 26)
bench.stand(victim, 6, 26)
t.give(attacker, "toolbox")

bench.use(caller, 8, 20, "berth_console")
bench.last_call()
-- The chamber's lamp, the mark's record and the sale all wait for a later tick.
t.click(buyer, 7, 28, assert(t.target_at(buyer, 7, 28, "cadaver_chamber")))
t.click(attacker, 6, 26, t.body_target(attacker, victim))
local sold = t.count_items("cola")
for _ = 1, 2 * t.tick_hz() do
    if t.ledger_rows("region_moved")[1] then
        break
    end
    ui_controls.vend(buyer, "cola")
    t.run_ticks(1)
end
bench.crossing(1)
t.run_seconds(3)

assert(t.count_items("cola") > sold, "the machine sells up to the launch")
local stocked = t.count_items("cola")
ui_controls.vend(buyer, "cola")
t.run_ticks(3)
assert(t.count_items("cola") == stocked + 1, "and no sale was left hanging: it sells on in flight")

-- The victim bleeds on a fresh tile in flight. That mark is put on record too.
local marked = #t.ledger_rows(FORENSICS)
assert(marked == 1, `the first wound's blood is on record, not {marked} times`)
for _, player in { victim, attacker } do
    t.move(player, "south")
    t.run_seconds(0.5)
end
local x, y = t.pos(victim)
t.click(attacker, x, y, t.body_target(attacker, victim))
t.run_seconds(1)
assert(#t.ledger_rows(FORENSICS) == 2, "and so is the second's, in flight")

-- A shut chamber with a thing in it lights its lamp a moment later.
assert(t.inspect(chamber, "Sprite") == "morgue3_s", "the lamp for things is lit")
assert(#t.script_errors() == 0)
