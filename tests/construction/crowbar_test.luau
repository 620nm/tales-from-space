local clock = require("@helpers/clock")
local power = require("@helpers/power")
local ui_controls = require("@helpers/ui_controls")
local access_bench = require("@helpers/access_bench")

-- The crowbar pries only what the motors have let go of: a powered
-- door opens on a click like any other, a dark one takes work and then
-- stays open, because an unpowered door has nothing to close itself
-- with. (Port of the Rust m4 crowbar test.)
t.world(
    [==[(
    name: "pry",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '+': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Door)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#.a++#",
                "######",
            ],
            structures: [(1, 1, "player_spawn"), (2, 1, "apn")],
            items: [(2, 1, "crowbar")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==],
    7
)

local p = t.join()

local function interrupt_pry(x: number, interrupt: () -> ())
    local orders = #t.ledger_rows("DoorOperation")
    local refused = #t.ledger_rows("ScriptEffectRefused")
    t.click(p, x, 1, assert(t.target_at(p, x, 1, "airlock")))
    t.run_seconds(0.5)
    local started = table.concat(t.messages(p), "\n")
    assert(started:find("jam the crowbar", 1, true), "the pry started before interruption")
    interrupt()
    t.run_seconds(3.25)
    assert(#t.ledger_rows("DoorOperation") == orders, "the interrupted pry sends no door order")
    assert(#t.ledger_rows("ScriptEffectRefused") == refused, "no stale handle is submitted")
    local messages = started .. table.concat(t.messages(p), "\n")
    assert(not messages:find("gives way", 1, true), "the interrupted pry reports no success")
end

t.tick()
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "crowbar"))) -- the crowbar
t.tick()
assert(t.hands(p).held == "crowbar", "in hand")
t.move(p, "east")
t.tick()

-- Powered: the crowbar handler passes, the native toggle opens it.
assert(assert(t.door_at(3, 1)).powered, "the shipped grid feeds this door")
t.click(p, 3, 1, assert(t.target_at(p, 3, 1)))
t.tick()
assert(not assert(t.door_at(3, 1)).open, "the airlock is still swinging")
t.run_seconds(0.6) -- the swing: tg's 0.6 seconds
assert(assert(t.door_at(3, 1)).open, "powered doors ignore the crowbar")
t.run_seconds(4.5) -- the 0.6 s swing + the 3 s autoclose + change
assert(not assert(t.door_at(3, 1)).open, "autoclosed")

-- Kill the power: the same click starts a pry do_after instead.
power.cut({}, { { 2, 1 } })
assert(not assert(t.door_at(3, 1)).powered, "the grid went dark")
-- Stepping out of reach cancels the wait even if the player returns in time.
interrupt_pry(3, function()
    t.move(p, "west")
    t.run_ticks(6)
    t.move(p, "east")
end)
assert(not assert(t.door_at(3, 1)).open, "the interrupted pry never opens the door")

-- Dropping the tool cancels the wait before it can issue a forced order.
interrupt_pry(3, function()
    t.drop(p)
end)
assert(not assert(t.door_at(3, 1)).open, "dropping the crowbar leaves the door closed")
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "crowbar")))
t.tick()
assert(t.hands(p).held == "crowbar", "the crowbar is back in hand")

t.click(p, 3, 1, assert(t.target_at(p, 3, 1)))
t.run_ticks(clock.deadline_ticks(2.5) + 2)
local starting = assert(t.door_at(3, 1))
assert(starting.moving and not starting.open, "the pry starts only after 2.5 seconds")
local early_messages = table.concat(t.messages(p), "\n")
assert(
    not early_messages:find("The door gives way.", 1, true),
    "the crowbar does not report success when the forced order merely starts"
)
t.run_ticks(clock.deadline_ticks(0.6) + 2) -- wait for the forced door operation
assert(assert(t.door_at(3, 1)).open, "pried open")
t.run_seconds(3.25)
assert(assert(t.door_at(3, 1)).open, "an unpowered door has no motors to autoclose with")

assert(#t.ledger_rows("SegmentDeenergized") == 1, "the power loss is on the record")
local pried: { SpecLedgerRow } = {}
for _, row in ipairs(t.ledger_rows("DoorOperation")) do
    if row.forced then
        table.insert(pried, row)
    end
end
assert(
    #pried == 1
        and pried[1].success
        and ui_controls.array(pried[1].at)[1] == 3
        and ui_controls.array(pried[1].at)[2] == 1,
    "the forced open names the door it opened"
)
local msgs = table.concat(t.messages(p), "\n")
assert(msgs:find("gives way", 1, true), "the door gave way: " .. msgs)

-- Removing a second closed door during the wait sends no forced order.
t.move(p, "east")
t.tick()
assert(not assert(t.door_at(4, 1)).powered, "the second door is also dark")
interrupt_pry(4, function()
    assert(t.destroy(assert(t.target_at(p, 4, 1, "airlock"))) == nil, "the door is removed")
end)
assert(t.door_at(4, 1) == nil, "the door is gone")
assert(#t.script_errors() == 0, "interruptions leave no script errors")

-- The same restricted face refuses the assistant while powered. Dark, it
-- moves at once with no wait, and a second pry shuts it again
-- (tg windowdoor.dm:468-482).
access_bench.world("restricted windoor pry", access_bench.spawn("assistant", 4)
    .. ", " .. access_bench.leaf(5, "windoor_secure", '{ "dir": "west", "access": "station.engineering" }'),
    '(4, 1, "crowbar")')
local q = t.join("assistant")
t.run_seconds(1)
t.click(q, 4, 1, assert(t.target_at(q, 4, 1, "crowbar")))
t.tick()
assert(t.hands(q).held == "crowbar")
local function west(): SpecDoorState
    return assert(t.door_on_face(5, 1, "west"))
end
local face = assert(t.target_at(q, 5, 1, "windoor_secure"))
assert(west().powered and not west().open)
t.click(q, 5, 1, face)
t.run_seconds(4)
local orders = t.ledger_rows("DoorOperation")
assert(#orders == 1 and not orders[1].forced and not orders[1].success, "the powered leaf checks access")
assert(not west().open and not west().moving and #t.ledger_rows("door_denied") == 1)

power.cut({ { 1, 2 } }, { { 2, 2 } })
assert(not west().powered)
t.messages(q)
t.click(q, 5, 1, face)
t.run_seconds(1)
orders = t.ledger_rows("DoorOperation")
assert(#orders == 2 and orders[2].forced and orders[2].success and west().open, "the dark face yields at once")
local face_heard = table.concat(t.messages(q), "\n")
assert(face_heard:find("gives way", 1, true), "the pry reports success")
assert(not face_heard:find("jam the crowbar", 1, true), "the face takes no timed pry")
t.click(q, 5, 1, face)
t.run_seconds(1)
orders = t.ledger_rows("DoorOperation")
assert(#orders == 3 and orders[3].forced and orders[3].success, "the second pry is a forced order")
assert(not west().open and not west().moving, "the second pry shuts the dark face")
assert(#t.script_errors() == 0, "the face pry leaves no script errors")
