-- A wired access point's button reaches barriers and firelocks through DiSL.
local clock = require("@helpers/clock")

local PRESET_BUTTON_X = 5
local PRESET_BUTTON_Y = 1
local TEST_BUTTON_X = 6
local TEST_BUTTON_Y = 2
local AIRLOCK_X = 1
local PRESET_BLAST_X = 2
local PRESET_SHUTTERS_X = 3
local FIRELOCK_X = 7
local BLAST_X = 9
local SHUTTERS_X = 11
local UNPOWERED_X = 12
local Y = 1

local function door(x: number): SpecDoorState
    return assert(t.door_at(x, Y), "a barrier occupies its map tile")
end

local function press(player: number, x: number, y: number): ()
    t.click(player, x, y, assert(t.target_at(player, x, y, "airlock_button")))
end

local function picture(player: number, x: number, prototype: string): string
    local target = assert(t.target_at(player, x, Y, prototype))
    return assert(t.seen(player, target).layers[1], "the leaf is visible").sprite
end

local function chest_brute(player: number): number
    local parts = assert(t.parts(player))
    return parts.chest.brute :: number
end

t.world_file("barriers.ron", 0)
local operator = t.join("engineer")
local blast_rider = t.join("assistant")
local shutter_rider = t.join("medic")
t.run_seconds(1)

assert(door(PRESET_BLAST_X).powered and door(PRESET_SHUTTERS_X).powered, "the shipped preset doors have power")
assert(door(BLAST_X).powered and door(SHUTTERS_X).powered, "the test circuit feeds both door profiles")
assert(not door(UNPOWERED_X).powered, "the isolated blast door has no power")
assert(door(PRESET_BLAST_X).open and not door(PRESET_SHUTTERS_X).open, "the preset pair starts mixed")
assert(door(BLAST_X).open and not door(SHUTTERS_X).open, "the test pair starts mixed")
assert(door(FIRELOCK_X).powered and door(FIRELOCK_X).open, "the linked firelock starts raised")

-- The two buttons are beside the operator and one another. The shipped preset
-- sends toggle to every linked barrier without asking for a state snapshot.
press(operator, PRESET_BUTTON_X, PRESET_BUTTON_Y)
t.run_seconds(3)
assert(not door(PRESET_BLAST_X).open and door(PRESET_SHUTTERS_X).open, "the shipped preset toggles a mixed pair")
assert(door(AIRLOCK_X).powered and not door(AIRLOCK_X).open, "the preset leaves a linked airlock alone")
assert(#t.ledger_rows("DoorOperation") == 2, "only the two linked barriers received motor orders")

-- A shut shutter ignores bare hands and bumps.
t.click(shutter_rider, SHUTTERS_X, Y, assert(t.target_at(shutter_rider, SHUTTERS_X, Y, "shutters")))
t.run_seconds(1.5)
assert(not door(SHUTTERS_X).open, "a bare hand cannot open the shutter")
t.move(shutter_rider, "east")
t.run_seconds(1.5)
local rider_x, rider_y = t.pos(shutter_rider)
assert(rider_x == 10 and rider_y == Y, "the closed shutter blocks the bump")
assert(not door(SHUTTERS_X).open and not door(SHUTTERS_X).moving, "the bump leaves the shutter shut")

-- The first test-controller request issues `toggle` blindly to every linked
-- barrier and firelock. Both firelock cards share this controller. The
-- physical leaf must toggle once and return one completion with its guest ID.
t.sounds(blast_rider)
t.sounds(shutter_rider)
press(operator, TEST_BUTTON_X, TEST_BUTTON_Y)
for _ = 1, t.tick_hz() do
    t.run_ticks(1)
    if door(BLAST_X).moving then
        break
    end
end
assert(door(BLAST_X).moving and door(SHUTTERS_X).moving, "the same broadcast starts both leaves")
assert(picture(blast_rider, BLAST_X, "blast_door") == "door_loading_closing", "blast door closing animation")
assert(picture(shutter_rider, SHUTTERS_X, "shutters") == "shutters_opening_e", "shutters open in their mapped direction")
t.run_ticks(clock.deadline_ticks(1.1))
assert(not door(BLAST_X).moving and door(SHUTTERS_X).moving, "only the blast door has reached rest at 1.1 s")
t.run_ticks(clock.deadline_ticks(1.388) - clock.deadline_ticks(1.1))
assert(not door(SHUTTERS_X).moving, "the shutters finish at 1.388 s")
assert(table.find(t.sounds(blast_rider), "blastdoor"), "the blast door motor is audible")
assert(table.find(t.sounds(shutter_rider), "shutter"), "the shutter motor is audible")
t.run_seconds(1)
assert(not door(BLAST_X).open and door(SHUTTERS_X).open, "toggle reverses each mixed state")
assert(not door(FIRELOCK_X).open and not door(FIRELOCK_X).latches.alarm, "a toggle closes without an alarm")
assert(not door(UNPOWERED_X).open, "an unpowered barrier refuses the toggle")
local refused = 0
for _, row in t.ledger_rows("DoorOperation") do
    if not row.success then
        refused += 1
    end
end
assert(refused == 1, "the unpowered barrier records one refused operation")

-- The guest requires four correlated replies before the next press can
-- issue an explicit open. The powered leaves then hold their position.
press(operator, TEST_BUTTON_X, TEST_BUTTON_Y)
t.run_seconds(3)
assert(door(BLAST_X).open and door(SHUTTERS_X).open, "after all toggle replies, open reaches both powered barriers")
assert(not door(UNPOWERED_X).open, "open cannot move the unpowered barrier")
t.run_seconds(8)
assert(door(BLAST_X).open and door(SHUTTERS_X).open, "open barriers hold without autoclose")
assert(door(FIRELOCK_X).open, "the firelock also holds an explicit button open")

-- Put one person in each leaf. The close order hurts each once and then shuts.
t.move(blast_rider, "east")
t.move(shutter_rider, "east")
t.run_ticks(2)
local blast_x, blast_y = t.pos(blast_rider)
local shutters_x, shutters_y = t.pos(shutter_rider)
assert(blast_x == BLAST_X and blast_y == Y, "the first person stands inside the blast door")
assert(shutters_x == SHUTTERS_X and shutters_y == Y, "the second person stands inside the shutters")

press(operator, TEST_BUTTON_X, TEST_BUTTON_Y)
t.run_seconds(0.8)
assert(door(BLAST_X).moving and door(SHUTTERS_X).moving, "both occupied barriers are closing")
assert(chest_brute(blast_rider) == 0 and chest_brute(shutter_rider) == 0, "neither crushes before coming to rest")
t.run_seconds(2.2)
assert(not door(BLAST_X).open and not door(SHUTTERS_X).open, "close shuts both occupied barriers")
assert(not door(FIRELOCK_X).open, "an explicit button close lowers the firelock")
assert(chest_brute(blast_rider) == 20 and chest_brute(shutter_rider) == 20, "each successful close deals 20 chest brute")
assert(assert(t.body(blast_rider)).posture == "lying", "the blast door knockdown lasts after the close")
assert(assert(t.body(shutter_rider)).posture == "lying", "the shutters knockdown lasts after the close")
local crushed = t.ledger_rows("lunatic/tfs:door_crushed")
assert(#crushed == 2, "one crush is recorded for each occupied barrier")

-- A second native close on already shut leaves is satisfied and cannot crush
-- either person again.
local before_retry = #t.ledger_rows("DoorOperation")
press(operator, TEST_BUTTON_X, TEST_BUTTON_Y)
t.run_seconds(3)
assert(#t.ledger_rows("DoorOperation") == before_retry + 4, "the repeat close reached all four leaves")
assert(not door(BLAST_X).moving and not door(SHUTTERS_X).moving, "a satisfied close starts no motion")
assert(#t.ledger_rows("lunatic/tfs:door_crushed") == 2, "a satisfied close does not repeat crush damage")
assert(chest_brute(blast_rider) == 20 and chest_brute(shutter_rider) == 20, "both bodies retain one 20-brute hit")
assert(#t.script_errors() == 0, "the controller and door handlers finish cleanly")

local composition = require("@helpers/composition")
local ui_controls = require("@helpers/ui_controls")

local function drawn_beneath(
    viewer: number,
    x: number,
    y: number,
    lower: string,
    upper: string
): boolean
    local low: number?, high: number? = nil, nil
    for index, name in t.drawn_at(viewer, x, y) do
        if name == lower and low == nil then
            low = index
        elseif name == upper then
            high = index
        end
    end
    return low ~= nil and high ~= nil and low < high
end

local function drawn_stack(viewer: number, x: number, y: number): string
    return table.concat(t.drawn_at(viewer, x, y), " < ")
end

local function sprite_of(viewer: number, x: number, y: number, prototype: string): string
    local target = assert(
        t.target_at(viewer, x, y, prototype),
        "missing " .. prototype .. " at " .. x .. "," .. y
    )
    return assert(t.seen(viewer, target).layers[1], "the leaf is visible").sprite
end

local function door_at_xy(x: number, y: number): SpecDoorState
    return assert(t.door_at(x, y), "a door occupies " .. x .. "," .. y)
end

local function take_item(player: number, x: number, y: number, id: string): ()
    if t.hands(player).held ~= nil then
        t.drop(player)
        t.run_ticks(2)
    end
    local target = assert(t.target_at(player, x, y, id), "missing item " .. id)
    t.click(player, x, y, target)
    t.run_ticks(2)
end

local function walk_east_steps(player: number, steps: number): ()
    local cooldown = clock.deadline_ticks(0.2) + 1
    for _ = 1, steps do
        t.move(player, "east")
        t.run_ticks(cooldown)
    end
end

-- Shutters close and open over a bare grille, a glass grille, a solid airlock,
-- a glass airlock, and both halves of a wide airlock, drawing beneath airlocks
-- while open and above them while closed.
t.world(
    [==[(
    name: "Shutters closing over allowed occupants",
    environment: (gravity_m_s2: Exact(9.80665)),
    files: {
        "ctl": (
            name: "ctl",
            ext: "disl",
            body: r#"
local presses = (mem('presses') or 0) + 1
local commands = {}
if event.kind ~= 'button' then
  return { commands = commands }
end
mem('presses', presses)
local op = if presses % 2 == 1 then 'close' else 'open'
for _, device in devices do
  if device.kind == 'door' and device.class == 'barrier' then
    commands[#commands + 1] = {
      mac = device.mac,
      id = 'ctl:' .. tostring(presses) .. ':' .. device.mac,
      op = op,
    }
  end
end
return { commands = commands, accepted = true }
"#,
        ),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'g': (composition: (components: [(component: "station_base"), (component: "grille")])),
        'w': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "window_pane")])),
    },
    levels: [(
        rows: [
            "#############",
            "#g.w........#",
            "#...........#",
            "#G.o........#",
            "#############",
        ],
        structures: [
            (6, 2, "player_spawn", { "jobs": "engineer" }),
            (2, 3, "apn"),
            (6, 3, "airlock_button", { "mount": "south" }),
            (8, 3, "access_point", { "device_link_1": "network_card", "file.ctl": true, "program.controller": "ctl", "mount": "south" }),
            (1, 1, "shutters", { "open": true }),
            (3, 1, "shutters", { "open": true }),
            (5, 1, "airlock"),
            (5, 1, "shutters", { "open": true }),
            (7, 1, "airlock.glass"),
            (7, 1, "shutters", { "open": true }),
            (9, 1, "airlock_wide"),
            (9, 1, "shutters", { "open": true }),
            (10, 1, "shutters", { "open": true }),
        ],
        links: [
            (8, 3, 6, 3),
            (8, 3, 1, 1),
            (8, 3, 3, 1),
            (8, 3, 5, 1, (child: Some((kind: Structure, index: 1, interface: 0)))),
            (8, 3, 7, 1, (child: Some((kind: Structure, index: 1, interface: 0)))),
            (8, 3, 9, 1, (child: Some((kind: Structure, index: 1, interface: 0)))),
            (8, 3, 10, 1, (child: Some((kind: Structure, index: 0, interface: 0)))),
        ],
        conduits: [
            (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 8, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
    )],
    roof: [
        ".............",
        ".............",
        ".............",
        ".............",
        ".............",
    ],
)]==],
    0
)
local op_allow = t.join("engineer")
t.run_seconds(1)

local allow_xs = { 1, 3, 5, 7, 9, 10 }
local door_pairs: { { x: number, name: string } } = {
    { x = 5, name = "airlock" },
    { x = 7, name = "glass airlock" },
    { x = 9, name = "wide airlock" },
    { x = 10, name = "wide airlock" },
}
local wide_w = assert(t.target_at(op_allow, 9, 1, "airlock_wide"), "missing west wide airlock half")
local wide_e = assert(t.target_at(op_allow, 10, 1, "airlock_wide"), "missing east wide airlock half")
for _, x in allow_xs do
    assert(door_at_xy(x, 1).powered and door_at_xy(x, 1).open, "shutter starts open at x=" .. x)
end
for _, pair in door_pairs do
    assert(
        drawn_beneath(op_allow, pair.x, 1, "shutters", pair.name),
        "open shutters draw beneath " .. pair.name .. " at x=" .. pair.x .. ": " .. drawn_stack(op_allow, pair.x, 1)
    )
end

press(op_allow, 6, 3)
t.run_seconds(3)
local shutter_targets: { [number]: SpecObservedTarget } = {}
for _, x in allow_xs do
    assert(not door_at_xy(x, 1).open and not door_at_xy(x, 1).moving, "shutter closes at x=" .. x)
    local target = assert(t.target_at(op_allow, x, 1, "shutters"), "missing shutters at " .. x .. ",1")
    shutter_targets[x] = target
    assert(assert(t.seen(op_allow, target).layers[1], "the leaf is visible").sprite == "shutters_closed_s", "shutter shows closed art at x=" .. x)
end
assert(assert(t.seen(op_allow, wide_w).layers[1], "west wide half visible").sprite == "door_wide_w", "west wide airlock half stays shut")
assert(assert(t.seen(op_allow, wide_e).layers[1], "east wide half visible").sprite == "door_wide_e", "east wide airlock half stays shut")
for _, pair in door_pairs do
    assert(
        drawn_beneath(op_allow, pair.x, 1, pair.name, "shutters"),
        "shut shutters draw above " .. pair.name .. " at x=" .. pair.x .. ": " .. drawn_stack(op_allow, pair.x, 1)
    )
end

press(op_allow, 6, 3)
t.run_seconds(3)
for _, x in allow_xs do
    assert(door_at_xy(x, 1).open and not door_at_xy(x, 1).moving, "shutter reopens at x=" .. x)
    assert(assert(t.seen(op_allow, shutter_targets[x]).layers[1], "the leaf is visible").sprite == "shutters_open_s", "shutter shows open art at x=" .. x)
end
for _, pair in door_pairs do
    assert(
        drawn_beneath(op_allow, pair.x, 1, "shutters", pair.name),
        "reopened shutters drop beneath " .. pair.name .. " at x=" .. pair.x .. ": " .. drawn_stack(op_allow, pair.x, 1)
    )
end
assert(#t.script_errors() == 0, "allowed-occupant shutter bench runs cleanly")

-- Shutters refuse to close over a wall, locker, vendor, or table.
t.world(
    [==[(
    name: "Shutters refusing blocked occupants",
    environment: (gravity_m_s2: Exact(9.80665)),
    files: {
        "ctl": (
            name: "ctl",
            ext: "disl",
            body: r#"
local presses = (mem('presses') or 0) + 1
local commands = {}
if event.kind ~= 'button' then
  return { commands = commands }
end
mem('presses', presses)
for _, device in devices do
  if device.kind == 'door' and device.class == 'barrier' then
    commands[#commands + 1] = {
      mac = device.mac,
      id = 'ctl:' .. tostring(presses) .. ':' .. device.mac,
      op = 'close',
    }
  end
end
return { commands = commands, accepted = true }
"#,
        ),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [(
        rows: [
            "###########",
            "#.#.......#",
            "#.........#",
            "#G.o......#",
            "###########",
        ],
        structures: [
            (5, 2, "player_spawn", { "jobs": "engineer" }),
            (2, 3, "apn"),
            (5, 3, "airlock_button", { "mount": "south" }),
            (7, 3, "access_point", { "device_link_1": "network_card", "file.ctl": true, "program.controller": "ctl", "mount": "south" }),
            (2, 1, "shutters", { "open": true }),
            (4, 1, "locker"),
            (4, 1, "shutters", { "open": true }),
            (6, 1, "shutters", { "open": true }),
            (8, 1, "table"),
            (8, 1, "shutters", { "open": true }),
        ],
        machines: [
            (6, 1, "vendor"),
        ],
        links: [
            (7, 3, 5, 3),
            (7, 3, 2, 1),
            (7, 3, 4, 1, (child: Some((kind: Structure, index: 1, interface: 0)))),
            (7, 3, 6, 1, (child: Some((kind: Structure, index: 0, interface: 0)))),
            (7, 3, 8, 1, (child: Some((kind: Structure, index: 1, interface: 0)))),
        ],
        conduits: [
            (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
    )],
    roof: [
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
    ],
)]==],
    0
)
local op_refuse = t.join("engineer")
t.run_seconds(1)

local refuse_xs = { 2, 4, 6, 8 }
for _, x in refuse_xs do
    assert(door_at_xy(x, 1).powered and door_at_xy(x, 1).open, "blocked shutter starts open at x=" .. x)
end

press(op_refuse, 5, 3)
t.run_seconds(3)
for _, x in refuse_xs do
    assert(door_at_xy(x, 1).open and not door_at_xy(x, 1).moving, "shutter refuses to close at x=" .. x)
end
local refuse_ops = t.ledger_rows("DoorOperation")
assert(#refuse_ops == 4, "all four blocked shutters received close orders")
for _, row in refuse_ops do
    assert(not row.success, "every blocked close was refused")
end
assert(#t.script_errors() == 0, "refused-occupant shutter bench runs cleanly")

-- A plain airlock with no crossing row is still blocked by glass, a shut
-- shutter, a shut airlock, and a body standing in the doorway.
t.world(
    [==[(
    name: "Plain airlock closing refusals",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'w': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "window_pane")])),
    },
    levels: [(
        rows: [
            "#########",
            "#.w.....#",
            "#.......#",
            "#G..o...#",
            "#########",
        ],
        structures: [
            (3, 2, "player_spawn", { "jobs": "engineer" }),
            (2, 2, "player_spawn", { "jobs": "assistant" }),
            (2, 3, "apn"),
            (2, 1, "airlock", { "open": true }),
            (3, 1, "shutters"),
            (3, 1, "airlock", { "open": true }),
            (3, 3, "airlock"),
            (4, 1, "airlock"),
            (4, 1, "airlock", { "open": true }),
            (6, 1, "airlock"),
            (2, 2, "airlock", { "open": true }),
        ],
        cycle_links: [(3, 1, South), (3, 3, North), (4, 1, East), (6, 1, West)],
        conduits: [
            (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
    )],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==],
    0
)
local op_plain = t.join("engineer")
local stander = t.join("assistant")
t.run_seconds(1)

local stand_x, stand_y = t.pos(stander)
assert(stand_x == 2 and stand_y == 2, "bystander stands inside the open airlock")
assert(door_at_xy(2, 1).powered and door_at_xy(2, 1).open, "airlock over glass grille starts open")
assert(door_at_xy(3, 1).powered and door_at_xy(3, 1).open, "airlock over shut shutter starts open")
assert(door_at_xy(4, 1).powered and door_at_xy(4, 1).open, "airlock over shut airlock starts open")
assert(door_at_xy(2, 2).powered and door_at_xy(2, 2).open, "airlock around bystander starts open")
assert(door_at_xy(3, 3).powered and not door_at_xy(3, 3).open, "shutter-tile cycle partner starts shut")
assert(door_at_xy(6, 1).powered and not door_at_xy(6, 1).open, "cycle partner starts shut")

t.click(op_plain, 2, 1, assert(t.target_at(op_plain, 2, 1, "airlock")))
t.click(op_plain, 3, 3, assert(t.target_at(op_plain, 3, 3, "airlock")))
t.click(op_plain, 2, 2, assert(t.target_at(op_plain, 2, 2, "airlock")))
t.run_seconds(1.5)
assert(door_at_xy(2, 1).open and not door_at_xy(2, 1).moving, "airlock stays open over glass grille")
assert(door_at_xy(3, 3).open, "shutter-tile cycle partner opens")
assert(door_at_xy(3, 1).open and not door_at_xy(3, 1).moving, "airlock stays open over shut shutters")
assert(sprite_of(op_plain, 3, 1, "shutters") == "shutters_closed_s", "underneath shutters stay shut")
assert(door_at_xy(2, 2).open and not door_at_xy(2, 2).moving, "airlock stays open over standing body")

walk_east_steps(op_plain, 2)
local plain_x, plain_y = t.pos(op_plain)
assert(plain_x == 5 and plain_y == 2, "operator walks beside the cycle partner")
t.click(op_plain, 6, 1, assert(t.target_at(op_plain, 6, 1, "airlock")))
t.run_seconds(1.5)
assert(door_at_xy(6, 1).open, "cycle partner opens")
assert(door_at_xy(4, 1).open and not door_at_xy(4, 1).moving, "airlock stays open over shut airlock")
assert(#t.script_errors() == 0, "plain airlock refusal bench runs cleanly")

-- Cycle links skip shutters and link the airlock underneath or above in both
-- spawn orders.
t.world(
    [==[(
    name: "Cycle links sharing tiles with shutters",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [(
        rows: [
            "#######",
            "#.....#",
            "#.....#",
            "#.....#",
            "#G.o..#",
            "#######",
        ],
        structures: [
            (3, 2, "player_spawn", { "jobs": "engineer" }),
            (2, 4, "apn"),
            (2, 1, "shutters", { "open": true }),
            (2, 1, "airlock", { "open": true }),
            (4, 1, "airlock"),
            (2, 3, "airlock", { "open": true }),
            (2, 3, "shutters", { "open": true }),
            (4, 3, "airlock"),
        ],
        cycle_links: [(2, 1, East), (4, 1, West), (2, 3, East), (4, 3, West)],
        conduits: [
            (x: 1, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
    )],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0
)
local op_cycle = t.join("engineer")
t.run_seconds(1)

for _, y in { 1, 3 } do
    assert(door_at_xy(2, y).powered and door_at_xy(4, y).powered, "cycle pair is powered at y=" .. y)
    assert(not door_at_xy(4, y).open, "partner airlock starts shut at y=" .. y)
end

t.click(op_cycle, 4, 1, assert(t.target_at(op_cycle, 4, 1, "airlock")))
t.click(op_cycle, 4, 3, assert(t.target_at(op_cycle, 4, 3, "airlock")))
t.run_seconds(1.2)
assert(door_at_xy(4, 1).open and door_at_xy(4, 3).open, "both partner airlocks open")
assert(not door_at_xy(2, 1).open, "shutter-before-airlock links the airlock")
assert(sprite_of(op_cycle, 2, 1, "airlock") == "door", "shutter-before-airlock airlock closes")
assert(drawn_beneath(op_cycle, 2, 1, "shutters", "airlock"), "shutter-before-airlock shutters stay open beneath closed airlock")
assert(door_at_xy(2, 3).open, "airlock-before-shutter shutters remain open on top")
assert(drawn_beneath(op_cycle, 2, 3, "shutters", "airlock"), "airlock-before-shutter shutters stay open beneath closed airlock")
assert(sprite_of(op_cycle, 2, 3, "airlock") == "door", "airlock-before-shutter airlock closes")

local function cycle_closes(): number
    local count = 0
    for _, row in t.ledger_rows("DoorClosed") do
        if row.actor and row.actor.kind == "system" and row.actor.source == "door_cycle_link" then
            count += 1
        end
    end
    return count
end
assert(cycle_closes() == 2, "opening both partners cycle-closed both airlocks")

-- Open both shared-tile airlocks before the partners' 3 s autoclose fires.
t.click(op_cycle, 2, 1, assert(t.target_at(op_cycle, 2, 1, "airlock")))
t.click(op_cycle, 2, 3, assert(t.target_at(op_cycle, 2, 3, "airlock")))
t.run_seconds(1.2)
assert(sprite_of(op_cycle, 2, 1, "airlock") == "door_open", "shutter-before-airlock airlock reopens")
assert(sprite_of(op_cycle, 2, 3, "airlock") == "door_open", "airlock-before-shutter airlock reopens")
assert(not door_at_xy(4, 1).open and not door_at_xy(4, 3).open, "reopening both shared-tile airlocks closes partners")
assert(cycle_closes() == 4, "reverse direction also records door_cycle_link closes")
assert(drawn_beneath(op_cycle, 2, 1, "shutters", "airlock"), "row 1 shutters stay open beneath reopened airlock")
assert(drawn_beneath(op_cycle, 2, 3, "shutters", "airlock"), "row 3 shutters stay open beneath reopened airlock")
assert(#t.script_errors() == 0, "cycle-link shutter bench runs cleanly")

-- Under shutters a player can unseal, reseal, pry, and refit a window pane,
-- shut shutters draw above the unsealed window pane entity, and building a
-- girder under shutters is refused.
t.world(
    [==[(
    name: "Construction under shutters",
    environment: (gravity_m_s2: Exact(9.80665)),
    files: {
        "ctl": (
            name: "ctl",
            ext: "disl",
            body: r#"
local presses = (mem('presses') or 0) + 1
local commands = {}
if event.kind ~= 'button' then
  return { commands = commands }
end
mem('presses', presses)
local op = if presses % 2 == 1 then 'close' else 'open'
for _, device in devices do
  if device.kind == 'door' and device.class == 'barrier' then
    commands[#commands + 1] = {
      mac = device.mac,
      id = 'ctl:' .. tostring(presses) .. ':' .. device.mac,
      op = op,
    }
  end
end
return { commands = commands, accepted = true }
"#,
        ),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'w': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "window_pane")])),
    },
    levels: [(
        rows: [
            "#######",
            "#.w...#",
            "#.....#",
            "#G.o..#",
            "#######",
        ],
        structures: [
            (3, 2, "player_spawn", { "jobs": "engineer" }),
            (2, 3, "apn"),
            (4, 3, "airlock_button", { "mount": "south" }),
            (5, 3, "access_point", { "device_link_1": "network_card", "file.ctl": true, "program.controller": "ctl", "mount": "south" }),
            (2, 1, "shutters", { "open": true }),
            (4, 1, "shutters", { "open": true }),
        ],
        items: [
            (2, 2, "screwdriver"),
            (3, 1, "crowbar"),
            (4, 2, "metal"),
        ],
        links: [
            (5, 3, 4, 3),
            (5, 3, 2, 1),
            (5, 3, 4, 1),
        ],
        conduits: [
            (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
    )],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0
)
local builder = t.join("engineer")
t.run_seconds(1)
assert(door_at_xy(2, 1).powered and door_at_xy(2, 1).open, "glazing shutters start open")
assert(door_at_xy(4, 1).powered and door_at_xy(4, 1).open, "girder-test shutters start open")

take_item(builder, 2, 2, "screwdriver")
t.click_component(builder, 2, 1, assert(t.component_instance(2, 1, "window_pane")))
t.run_seconds(4.5)
assert(t.ledger_has("StructureStep", "window_pane", "remove_component"), "pane unseals under shutters")
assert(t.target_at(builder, 2, 1, "window_pane_unsealed") ~= nil, "unsealed pane frame stands under shutters")
assert(composition.matches(2, 1, { "station_base", "grille" }), "grille remains under unsealed pane")

-- Close shutters with an empty hand to verify draw order above the pane entity.
t.drop(builder)
t.run_ticks(2)
press(builder, 4, 3)
t.run_seconds(2)
assert(not door_at_xy(2, 1).open, "shutters close over unsealed window pane")
assert(
    drawn_beneath(builder, 2, 1, "unsealed window pane", "shutters"),
    "shut shutters draw above unsealed window pane: " .. drawn_stack(builder, 2, 1)
)
press(builder, 4, 3)
t.run_seconds(2)
assert(door_at_xy(2, 1).open, "shutters reopen for refitting")

take_item(builder, 3, 2, "screwdriver")
t.click(builder, 2, 1, assert(t.target_at(builder, 2, 1, "window_pane_unsealed")))
t.run_seconds(4.5)
assert(
    composition.matches(2, 1, { "station_base", "grille", "window_pane" }),
    "screwdriver reseals pane under shutters"
)
assert(t.target_at(builder, 2, 1, "window_pane_unsealed") == nil, "unsealed frame is gone after reseal")

t.click_component(builder, 2, 1, assert(t.component_instance(2, 1, "window_pane")))
t.run_seconds(4.5)
take_item(builder, 3, 1, "crowbar")
t.click(builder, 2, 1, assert(t.target_at(builder, 2, 1, "window_pane_unsealed")))
t.run_seconds(10.5)
assert(composition.matches(2, 1, { "station_base", "grille" }), "crowbar pries pane free under shutters")
assert(t.count_items("glass") > 0, "prying yields glass sheets")

take_item(builder, 2, 1, "glass")
t.click_component(builder, 2, 1, assert(t.component_instance(2, 1, "grille")))
t.run_seconds(2.5)
assert(
    composition.matches(2, 1, { "station_base", "grille", "window_pane" }),
    "two glass sheets refit the window pane under shutters"
)

local _ = t.messages(builder)
take_item(builder, 4, 2, "metal")
ui_controls.build(builder, "metal", "girder", 4, 1)
t.run_ticks(4)
local build_said = t.messages(builder)
assert(#build_said > 0, "building a girder under shutters reports a refusal")
for _, message in build_said do
    assert(message ~= "You start assembling a girder.", "girder assembly never starts under shutters")
end
assert(not t.ledger_has("StructureStep", "girder", "built"), "no girder rises under shutters")
assert(t.target_at(builder, 4, 1, "girder") == nil, "no girder exists under shutters")
assert(#t.script_errors() == 0, "construction-under-shutters bench runs cleanly")
