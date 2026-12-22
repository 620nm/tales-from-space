-- Power, later orders and replacement must not transfer a bump to another cycle.
local bench = require("@helpers/access_bench")
local power = require("@helpers/power")
local clock = require("@helpers/clock")

local function west(): SpecDoorState
    return assert(t.door_on_face(5, 1, "west"))
end

local function bump(): number
    bench.world("windoor hold", bench.spawn("captain", 4)
        .. ', (5, 1, "windoor", { "dir": "west", "access": "station.engineering" })', "")
    local player = t.join("captain")
    t.run_seconds(1)
    assert(west().powered and not west().open, "closed leaf on the bench grid")
    t.move(player, "east")
    t.run_seconds(1)
    assert(west().open and not west().moving, "the authorized bump reached rest")
    return player
end

-- The due time passes in darkness. Power coming back closes the leaf
-- 6 s later (tg door.dm:2,753-756), seen by the next 1 s retry.
bump()
power.cut({ { 1, 2 } }, { { 2, 2 } })
assert(not west().powered, "the motor lost power")
t.run_seconds(6)
assert(west().open and not west().moving, "a due close cannot force a dark leaf")
t.set_store_charge(2, 2, 1)
power.pass() -- the charged cell reopens the APN gates
power.pass() -- the next electrical pass delivers through them
assert(west().powered, "the APN supplies the motor again")
t.run_seconds(5.9)
assert(west().open and not west().moving, "power back waits 6 s before closing")
t.run_seconds(2.2)
assert(not west().open and not west().moving, "the expired deadline survived the outage")
assert(#t.script_errors() == 0, "power recovery is clean")

-- A credentialed hand cancels even when the motor cannot move.
local dark = bump()
power.cut({ { 1, 2 } }, { { 2, 2 } })
assert(not west().powered)
t.click(dark, 5, 1, assert(t.target_at(dark, 5, 1, "windoor")))
t.tick()
assert(table.concat(t.messages(dark), " "):find("no power", 1, true), "hand activation reached the dark motor")
t.set_store_charge(2, 2, 1)
t.run_seconds(8)
assert(west().powered and west().open and not west().moving, "the accepted hand superseded the wait")

local player = bump()
local function click(): ()
    t.click(player, 5, 1, assert(t.target_at(player, 5, 1, "windoor")))
    t.run_seconds(1)
end
click()
assert(not west().open and not west().moving, "manual close")
click()
assert(west().open and not west().moving, "manual reopen")
t.run_seconds(6)
assert(west().open and not west().moving, "a stale bump cannot close a later hand opening")
assert(#t.script_errors() == 0, "manual supersession is clean")

local owner = bump()
local old = assert(t.target_at(owner, 5, 1, "windoor"))
assert(t.destroy(old) == nil)
assert(t.door_on_face(5, 1, "west") == nil)
t.staff_edit({
    Spawn = {
        kind = "structure",
        prototype = "windoor",
        pos = { x = 5, y = 1 },
        properties = { facing = "west", open = true },
    },
})
assert(west().open)
local orders = #t.ledger_rows("DoorOperation")
t.run_seconds(6)
assert(west().open and not west().moving, "the new owner inherited no timer")
assert(#t.ledger_rows("DoorOperation") == orders, "no order targeted the replacement")
assert(#t.script_errors() == 0, "the old timer left no stale handle")

-- Three batches of 256 native completions from an adjacent leaf leave
-- this bump's rest queued beyond the tick when the motor stops.
bench.world("deferred rest", bench.spawn("captain", 4)
    .. ', (5, 1, "windoor", { "dir": "west", "access": "station.engineering" }), (3, 1, "windoor", { "dir": "east" })', "")
local bumper = t.join("captain")
t.run_seconds(1)
local leaf = assert(t.target_at(bumper, 5, 1, "windoor"))
t.click(bumper, 3, 1, assert(t.target_at(bumper, 3, 1, "windoor")))
t.run_seconds(1)
local other = nil
for _, row in t.ledger_rows("entity_field_set") do
    if row.key == "lunatic/tfs:windoor_deadline" then
        other = row.entity
    end
end
assert(type(other) == "number", "the neighbor has a known ID: " .. tostring(other))
t.move(bumper, "east")
t.run_ticks(clock.deadline_ticks(0.9))
assert(west().moving and west().open, "one tick left before rest")
local backlog = 3 * 256
for i = 1, backlog do
    t.staff_edit({ Property = { target = other, path = "open", value = i % 2 == 0 } })
end
assert(#t.ledger_rows("DoorOpened") >= backlog / 2, "staff changes reached the other motor")
t.tick()
local rested = t.now()
assert(west().open and not west().moving, "motor at rest")
assert(t.field(leaf, "lunatic/tfs:windoor_deadline") == nil, "rest delivery is still queued")
t.run_ticks(clock.deadline_ticks(5) - 1)
assert(not west().moving and west().open)
t.tick()
assert(t.now() == rested + clock.deadline_ticks(5) and west().moving, "rest time determines close")
assert(#t.script_errors() == 0)

-- A crowbar pry keeps tg's sticky autoclose (windowdoor.dm:146,458-461,
-- 476-480): pried shut and open again in the dark, a bumped leaf still
-- closes 6 s after power returns (door.dm:681-683,753-756). A hand
-- activation clears it, so the same pries after a hand toggle stay open.
local function pried_after(hand_toggle: boolean): ()
    bench.world("windoor pry", bench.spawn("captain", 4)
        .. ', (5, 1, "windoor", { "dir": "west", "access": "station.engineering" })', '(4, 1, "crowbar")')
    local pryer = t.join("captain")
    t.run_seconds(1)
    t.click(pryer, 4, 1, assert(t.target_at(pryer, 4, 1, "crowbar")))
    t.run_ticks(2)
    assert(t.hands(pryer).held == "crowbar", "the crowbar is held")
    t.move(pryer, "east")
    t.run_seconds(1)
    assert(west().open and not west().moving, "the bump opened the leaf")
    if hand_toggle then
        t.click(pryer, 5, 1, assert(t.target_at(pryer, 5, 1, "windoor")))
        t.run_seconds(1)
        t.click(pryer, 5, 1, assert(t.target_at(pryer, 5, 1, "windoor")))
        t.run_seconds(1)
        assert(west().open and not west().moving, "the hand shut and reopened it")
    end
    power.cut({ { 1, 2 } }, { { 2, 2 } })
    assert(not west().powered, "the motor lost power")
    t.run_seconds(6)
    t.click(pryer, 5, 1, assert(t.target_at(pryer, 5, 1, "windoor")))
    t.run_seconds(1.5)
    assert(not west().open and not west().moving, "the crowbar pries the dark leaf shut")
    t.click(pryer, 5, 1, assert(t.target_at(pryer, 5, 1, "windoor")))
    t.run_seconds(1.5)
    assert(west().open and not west().moving, "and open again")
    t.set_store_charge(2, 2, 1)
    power.pass()
    power.pass()
    assert(west().powered, "the APN supplies the motor again")
    t.run_seconds(5.9)
    assert(west().open and not west().moving, "power back waits 6 s")
end

pried_after(false)
t.run_seconds(2.2)
assert(not west().open and not west().moving, "the pried leaf keeps its autoclose and shuts")
pried_after(true)
t.run_seconds(2.2)
assert(west().open and not west().moving, "a hand toggle cleared autoclose; the pried leaf stays open")
assert(#t.script_errors() == 0, "pried leaves are clean")
