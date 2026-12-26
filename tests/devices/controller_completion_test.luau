-- Every order a guest issues is answered to the guest once, even when two
-- orders share one request id (docs/construction/scripted-doors.md). The
-- reference airlock's `seal()` (reference/scripts/airlock.luau) does exactly
-- this: a bolt and an emergency latch, one id, one door.
--
-- The second completion bolts the airlock. A windoor replies unsupported
-- under the same id, so the guest opens that leaf by the sender's MAC.
local slot_rows = require("@helpers/slot_rows")

local DOOR_X = 6
local DOOR_Y = 1
local PROGRAM = [==[
local c = {}
if event.kind == 'button' then
  if event.sequence > 1 then
    local last = mem('last') or 1
    local ok = event.sequence == last + 1
    if ok then mem('last', event.sequence) end
    return { commands = c, accepted = ok }
  end
  for _, d in ipairs(devices) do
    if d.kind == 'door' then
      table.insert(c, { mac = d.mac, op = 'bolt', bolted = false, id = 'seal' })
      table.insert(c, { mac = d.mac, op = 'emergency', emergency = true, id = 'seal' })
    end
  end
  return { commands = c, accepted = true, status = 'working' }
end
if event.kind == 'door' and event.id == 'seal' then
  if event.operation == 'set_bolted' then
    if not event.success and event.reason == 'unsupported' then mem('missing', event.mac) end
  elseif event.operation == 'set_emergency' and event.success then
    table.insert(c, { mac = event.mac, op = 'bolt', bolted = true, id = 'after' })
  elseif event.operation == 'set_emergency' and not event.success
      and event.reason == 'unsupported' and mem('missing') == event.mac then
    table.insert(c, { mac = event.mac, op = 'open', id = 'unsupported' })
  end
  return { commands = c, status = 'idle' }
end
return { commands = c }
]==]

t.world(
    [==[(
    name: "shared id seal",
    files: {
        "sealer": (name: "sealer", ext: "disl", body: r#"]==] .. PROGRAM .. [==[
"#),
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
                (5, 1, "player_spawn"),
                (4, 2, "access_point", { "device_link_1": "network_card", "file.sealer": true, "program.controller": "sealer", "mount": "south" }),
                (6, 2, "airlock_button", { "mount": "south" }),
                (6, 1, "airlock"),
                (7, 1, "windoor", { "dir": "west", "access": "station.engineering" }),
                (2, 2, "apn"),
            ],
            links: [(4, 2, 6, 2), (4, 2, 6, 1), (4, 2, 7, 1)],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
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
    ],
)]==],
    0
)

local crew = t.join()
t.run_seconds(1.0)
local door = assert(t.door_at(DOOR_X, DOOR_Y))
assert(not door.latches.bolted and not door.latches.emergency, "the leaf starts with neither latch")

-- An unsolicited completion: a hand works the leaf the program never
-- ordered. Its completion reaches the door's scope, and `settle` keeps
-- it from the guest.
local runs_before = #slot_rows.of("disl_run", "controller")
t.click(crew, DOOR_X, DOOR_Y, assert(t.target_at(crew, DOOR_X, DOOR_Y, "airlock")))
t.run_seconds(2.0)
assert(assert(t.door_at(DOOR_X, DOOR_Y)).open, "a hand opened the leaf")
t.click(crew, DOOR_X, DOOR_Y, assert(t.target_at(crew, DOOR_X, DOOR_Y, "airlock")))
t.run_seconds(2.0)
assert(not assert(t.door_at(DOOR_X, DOOR_Y)).open, "and closed it again")
assert(#slot_rows.of("disl_run", "controller") == runs_before, "the guest heard nothing of a hand's door")

t.click(crew, 6, 2, assert(t.target_at(crew, 6, 2, "airlock_button")))
-- Allow both devices to reply and receive their follow-up orders.
t.run_seconds(3.0)

door = assert(t.door_at(DOOR_X, DOOR_Y))
assert(door.latches.emergency, "the guest's second order, the emergency latch, landed")
assert(
    door.latches.bolted,
    "the emergency completion reached the guest despite sharing the bolt's id"
)
assert(assert(t.door_on_face(7, 1, "west")).open, "the unsupported reply identifies its windoor")
-- One full packet. The guest accepts only a gapless sequence and keeps
-- its own watermark, separate from the receiver's deduplication field.
local before_batch = #slot_rows.of("disl_run", "controller")
local button = assert(t.target_at(crew, 6, 2, "airlock_button"))
for _ = 1, 16 do
    t.click(crew, 6, 2, button)
end
t.run_seconds(1.0)
local batch = slot_rows.of("disl_run", "controller")
assert(#batch == before_batch + 16, "all sixteen requests reached the guest")
assert(batch[#batch].tick == batch[before_batch + 1].tick, "one delivery tick")
local host = assert(t.target_at(crew, 4, 2, "access_point"))
local seen = t.field(host, "lunatic/tfs:controller_request") :: { { seq: number } }
assert(#seen == 1 and seen[1].seq == 17, "the guest accepted the entire packet in order")

assert(#t.script_errors() == 0, "no handler faulted on the way")
assert(#t.ledger_rows("disl_fault") == 0, "and the guest never faulted")
