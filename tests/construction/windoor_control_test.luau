-- An explicit open or a successful close supersedes the bump. Reuse a
-- hand order's ID to check the guest receives only its own acknowledgment.
local clock = require("@helpers/clock")
local controls = require("@helpers/ui_controls")
local PROGRAM = [==[
local operation = '%s'
local commands = {}
if event.kind == 'button' then
  for index = 1, #devices do
    local device = devices[index]
    if device.kind == 'door' then
      commands[#commands + 1] = { mac = device.mac, op = operation, id = 'lunatic/tfs:windoor/click' }
    end
  end
  return { commands = commands, accepted = true, status = 'working' }
end
if event.kind == 'door' and event.id == 'lunatic/tfs:windoor/click' and event.operation == operation then
  return { commands = commands, status = 'idle' }
end
return { commands = commands }
]==]

local MAP = [==[(
    name: "windoor controller hold",
    files: {
        "opener": (name: "opener", ext: "disl", body: r#"]==] .. PROGRAM .. [==["#),
    },
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'A': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#GAo....#",
                "#########",
            ],
            structures: [
                (6, 1, "player_spawn", { "jobs": "engineer" }),
                (4, 1, "player_spawn", { "jobs": "assistant" }),
                (7, 1, "player_spawn", { "jobs": "medic" }),
                (5, 1, "crate"),
                (4, 2, "access_point", { "device_link_1": "network_card", "file.opener": true, "program.controller": "opener", "mount": "south" }),
                (7, 2, "airlock_button", { "mount": "south" }),
                (6, 1, "windoor", { "dir": "west", "access": "station.engineering" }),
                (2, 2, "apc"),
            ],
            items: [(6, 1, "doorjack")],
            links: [(4, 2, 7, 2), (4, 2, 6, 1)],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==]

local function leaf(): SpecDoorState
    return assert(t.door_on_face(6, 1, "west"))
end

local function bump(operation: "open" | "close"): number
    t.world(string.format(MAP, operation), 0)
    local engineer = t.join("engineer")
    t.run_seconds(1)
    assert(leaf().powered and not leaf().open, "the restricted west-facing windoor is powered and shut")
    t.move(engineer, "west")
    t.run_seconds(1)
    assert(leaf().open and not leaf().moving, "the engineer's bump reached rest")
    assert(#t.ledger_rows("door_denied") == 0, "the engineer's bump passes access")
    return engineer
end

local function press(player: number): ()
    t.click(player, 7, 2, assert(t.target_at(player, 7, 2, "airlock_button")))
end

local engineer = bump("open")
-- The guest's command repeats open against an already open, restricted leaf.
local runs_before = #t.ledger_rows("disl_run")
press(engineer)
t.run_seconds(2)
local door = leaf()
assert(door.open and not door.moving, "the authorized command does not move an already open leaf")
assert(
    #t.ledger_rows("disl_run") == runs_before + 2,
    "the guest receives exactly the button event and its matching open acknowledgement"
)

local replies = t.ledger_rows("DoorOperation")
assert(#replies == 1 and replies[1].success and not replies[1].forced, "ordinary open acknowledged")

-- The original five-second deadline has passed.
t.run_seconds(6)
door = leaf()
assert(door.open and not door.moving, "the actor-less command canceled the bump close deadline")
assert(#t.script_errors() == 0, "the windoor and guest handlers complete cleanly")

-- A controller close spans the original deadline. Keep the wait until
-- physical success, then retire it without issuing a second order.
local closer = bump("close")
local target = assert(t.target_at(closer, 6, 1, "windoor"))
local function deadline(door_target: SpecObservedTarget): unknown
    return controls.record(t.field(door_target, "lunatic/tfs:windoor_deadline")).due
end
local due = controls.number(deadline(target))
t.run_ticks(due - t.now() - clock.deadline_ticks(0.8))
press(closer)
while t.now() < due and not leaf().moving do
    t.tick()
end
assert(t.now() < due and leaf().moving, "the controller started the close")
assert(deadline(target) == due, "the motor has not committed the close yet")
t.run_seconds(1.5)
assert(not leaf().open and not leaf().moving and #t.ledger_rows("DoorOperation") == 1)
assert(deadline(target) == nil, "a successful close retired the bump wait")
assert(#t.script_errors() == 0)

-- A failed guest close must leave the original bump deadline intact.
local rider = bump("close")
local helper = t.join("assistant")
local operator = t.join("medic")
t.run_seconds(0.2)
local held = assert(t.target_at(rider, 6, 1, "windoor"))
local original = controls.number(deadline(held))
t.drag(rider, 6, 1, t.body_target(rider, rider), 5, 1, assert(t.target_at(rider, 5, 1, "crate")))
t.run_seconds(2.2)
assert(t.pos(rider) == 5, "the rider mounted the crate")
t.click(helper, 5, 1, assert(t.target_at(helper, 5, 1, "crate")))
t.run_seconds(0.2)
press(operator)
t.run_seconds(1)
local refused = t.ledger_rows("DoorOperation")
assert(#refused == 1 and not refused[1].success and leaf().open, "rider blocked the guest close")
t.run_ticks(original - t.now() - 1)
assert(not leaf().moving and leaf().open)
t.tick()
assert(leaf().moving, "the original deadline still governs the automatic close")
t.run_seconds(1)
local settled = t.ledger_rows("DoorOperation")
assert(#settled == 2 and settled[2].success and not leaf().open)
assert(#t.script_errors() == 0)

-- The same controller cannot command a damaged, powered door.
t.world(string.format(MAP, "close"), 0)
local user = t.join("engineer")
t.run_seconds(1)
t.click(user, 6, 1, assert(t.target_at(user, 6, 1, "doorjack")))
t.tick()
t.click(user, 6, 1, assert(t.target_at(user, 6, 1, "windoor")))
t.run_seconds(2)
assert(leaf().open and leaf().powered, "the doorjack bypass opened the leaf")
t.drop(user)
t.tick()
press(user)
t.run_seconds(2)
local orders = t.ledger_rows("DoorOperation")
assert(#orders == 2 and orders[1].forced and orders[1].success)
assert(not orders[2].forced and not orders[2].success and leaf().open, "guest close denied after damage")
assert(#t.script_errors() == 0)
