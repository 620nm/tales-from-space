-- A powered air alarm closes its hub's firelocks on a real hazard, then
-- opens them when a separate scrubber restores the isolated sensor chamber.
local laptop = require("@helpers/laptop")
local power = require("@helpers/power")
local scrubber_window = require("@helpers/scrubber_window")
local ui_controls = require("@helpers/ui_controls")

local ALARM_X, CHAMBER_Y = 1, 1
local FULL_X, HEAVY_X, EDGE_X = 7, 9, 11
local BLAST_X, OTHER_HUB_X = 13, 5
local HALL_Y = 2

local function door(x: number, y: number): SpecDoorState
    if x == EDGE_X then
        return assert(t.door_on_face(x, y, "east"))
    end
    return assert(t.door_at(x, y), "a linked leaf stands there")
end

local function chest_brute(player: number): number
    return assert(t.parts(player)).chest.brute :: number
end

local function alarm_danger(): string
    local alarm = assert(t.structure_at(ALARM_X, CHAMBER_Y), "the sensor chamber has an alarm")
    local status = ui_controls.record(alarm.fields["lunatic/tfs:air_alarm_status"])
    return ui_controls.text(status.danger)
end

local function visible_layer(player: number, x: number, prototype: string, sprite: string): boolean
    local target = assert(t.target_at(player, x, HALL_Y, prototype))
    for _, layer in t.seen(player, target).layers do
        if layer.sprite == sprite then
            return true
        end
    end
    return false
end

local function operations(): number
    return #t.ledger_rows("DoorOperation")
end

local function tracer(x: number): number
    return assert(t.room_gas(x, HALL_Y)).co2 or 0
end

t.world(
    [==[(
    name: "Firelocks on alarm hubs",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [(
        rows: [
            "################",
            "#..#o..#.g##...#",
            "#.o#...........#",
            "#g.#############",
            "################",
        ],
        structures: [
            (1, 2, "player_spawn", { "jobs": "engineer" }),
            (6, 2, "player_spawn", { "jobs": "captain" }),
            (8, 2, "player_spawn", { "jobs": "assistant" }),
            (10, 2, "player_spawn", { "jobs": "medic" }),
            (1, 1, "air_alarm", { "device_link_1": "network_card", "mount": "north" }),
            (5, 1, "air_alarm", { "device_link_1": "network_card", "mount": "north" }),
            (2, 1, "air_scrubber", "off", { "pipe": "south" }),
            (2, 3, "apc"),
            (8, 1, "apn"),
            (4, 2, "access_point", { "device_link_1": "network_card", "mount": "south" }),
            (7, 2, "firelock"),
            (9, 2, "firelock.heavy"),
            (11, 2, "firelock_edge", { "dir": "east" }),
            (13, 2, "blast_door", { "open": true }),
            (5, 2, "firelock"),
        ],
        items: [(6, 2, "crowbar"), (8, 2, "laptop"), (10, 2, "laptop")],
        links: [
            (8, 1, 1, 1),
            (8, 1, 5, 1),
            (8, 1, 7, 2, (child: Some((kind: Structure, index: 0, interface: 0)))),
            (8, 1, 9, 2, (child: Some((kind: Structure, index: 0, interface: 0)))),
            (8, 1, 11, 2, (child: Some((kind: Structure, index: 0, interface: 0)))),
            (8, 1, 13, 2),
            (4, 2, 5, 2, (child: Some((kind: Structure, index: 0, interface: 0)))),
        ],
        conduits: [
            (x: 8, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 9, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 12, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 13, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
            (x: 3, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
        ],
    )],
    roof: ["................", "................", "................", "................", "................"],
)]==],
    0
)
t.set_environment({ sink_k = 293.15, insolation = 0 })
t.set_round_flag("lunatic/tfs:breathing", false)
local tech = t.join("engineer")
local rescuer = t.join("captain")
local rider = t.join("assistant")
local passer = t.join("medic")
t.run_seconds(6)

for _, x in { FULL_X, HEAVY_X, EDGE_X } do
    local leaf = door(x, HALL_Y)
    assert(leaf.powered, "the firelock has power at x=" .. x)
    assert(leaf.open and not leaf.latches.alarm, "starts open and clear at x=" .. x)
end
assert(door(OTHER_HUB_X, HALL_Y).powered and door(OTHER_HUB_X, HALL_Y).open, "the second direct hub's firelock starts open")
assert(door(BLAST_X, HALL_Y).open, "the ordinary linked blast door starts open")
assert(alarm_danger() == "none", "the isolated alarm starts clear")
assert(visible_layer(rider, FULL_X, "firelock", "firelock_open"), "the standard glass door is raised")
assert(visible_layer(rider, HEAVY_X, "firelock.heavy", "firelock_heavy_open"), "heavy paint is distinct")
assert(visible_layer(passer, EDGE_X, "firelock_edge", "firelock_edge_open_e"), "the edge faces east")
assert(t.target_at(rescuer, EDGE_X, HALL_Y, "firelock_edge"), "sight spans the open hallway")

-- These panels require a held laptop. The fixture sweep uses a bare hand.
local function inspect(player: number, x: number, id: string): ()
    local panel = assert(laptop.connect(player, x, HALL_Y, id), id .. " accepts the laptop")
    local slots = ui_controls.rows(panel.program_slots)
    assert(#slots == 1 and slots[1].id == "firelock" and slots[1].file == "firelock.disl", id .. " runs the stock program")
    local sides: { string } = {}
    for _, reading in ui_controls.rows(panel.readouts) do
        if reading.subject ~= nil then
            local subject = ui_controls.record(reading.subject)
            local slot = ui_controls.record(subject.interface)
            assert(subject.sprite == "network_card", "the contact shows the fitted card")
            sides[#sides + 1] = ui_controls.text(slot.name)
        end
    end
    assert(#sides == 2 and sides[1] == "Side A" and sides[2] == "Side B", id .. " shows both named sockets")
    laptop.close(player)
end
laptop.ready(rider, 8, HALL_Y)
inspect(rider, FULL_X, "firelock")
inspect(rider, HEAVY_X, "firelock.heavy")
laptop.ready(passer, 10, HALL_Y)
inspect(passer, EDGE_X, "firelock_edge")

-- Stand on the whole-tile leaf so a close at rest has one visible consequence.
t.move(rider, "east")
t.move(passer, "east")
t.run_ticks(2)
local rider_x, rider_y = t.pos(rider)
assert(rider_x == HEAVY_X and rider_y == HALL_Y, "the rider occupies the open heavy firelock")

local before_hazard = operations()
assert(t.foul_room(ALARM_X, CHAMBER_Y, "plasma", 1.0), "inject real plasma into the isolated sensor chamber")
t.run_seconds(10)
assert(alarm_danger() == "hazard", "the stock air alarm sees hazardous air")
assert(assert(t.structure_at(ALARM_X, CHAMBER_Y)).sprite == "air_alarm_hazard_n", "the alarm keeps its hazard lamp")
for _, x in { FULL_X, HEAVY_X, EDGE_X } do
    local leaf = door(x, HALL_Y)
    assert(not leaf.open and not leaf.moving and leaf.latches.alarm, "only the alarm's firelock siblings close and latch")
end
assert(door(OTHER_HUB_X, HALL_Y).open and not door(OTHER_HUB_X, HALL_Y).latches.alarm, "the separate-hub firelock stays open")
assert(door(BLAST_X, HALL_Y).open, "the ordinary barrier ignores the alarm message")
assert(operations() == before_hazard + 3, "one alarm transition orders one close per linked firelock")
assert(chest_brute(rider) == 20, "the occupied whole-tile firelock deals one 20-brute hit at rest")
assert(t.pos(passer) == EDGE_X and chest_brute(passer) == 0, "standing beside a closing face is safe")
assert(visible_layer(passer, EDGE_X, "firelock_edge", "firelock_edge_alarm_e"), "the active lamp follows the face")
assert(t.target_at(rescuer, HEAVY_X, HALL_Y, "firelock.heavy"), "the lowered glass passes sight")
assert(not t.target_at(rescuer, EDGE_X, HALL_Y, "firelock_edge"), "the heavy firelock blocks sight")
assert(t.target_at(passer, BLAST_X, HALL_Y, "blast_door"), "the edge passes sight")
t.move(passer, "east")
t.run_seconds(1)
assert(t.pos(passer) == EDGE_X, "the lowered face blocks the crossing")

local alarm_sounded = false
for _, sound in t.sounds(rider) do
    if sound:find("fire_alarm_", 1, true) then
        alarm_sounded = true
    end
end
assert(alarm_sounded, "a nearby firelock sounds its siren")

local closed_operations = operations()
t.run_seconds(8)
assert(operations() == closed_operations, "repeated hazard reports do not issue another close")
assert(chest_brute(rider) == 20, "a repeated hazard cannot crush twice")

-- Lose only the alarming box. The other, healthy box and all firelock
-- motors stay powered. An outage cannot turn that box's clear into a release.
power.cut({ { 1, 3 } }, { { 2, 3 } })
t.run_seconds(5)
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_n", "the chamber alarm is dark")
assert(assert(t.structure_at(5, 1)).sprite == "air_alarm_lit_n", "the other alarm still reports clean air")
assert(door(FULL_X, HALL_Y).powered and not door(FULL_X, HALL_Y).open and operations() == closed_operations,
    "a lost report cannot release the seal")
t.click(rescuer, 6, HALL_Y, assert(t.target_at(rescuer, 6, HALL_Y, "crowbar")))
t.run_ticks(2)
t.use_item(rescuer, assert(t.target_at(rescuer, FULL_X, HALL_Y, "firelock")), "secondary")
t.run_seconds(2)
assert(door(FULL_X, HALL_Y).open, "a crowbar still works while the alarm is dark")
t.run_seconds(5)
local held_operations = operations()
assert(not door(FULL_X, HALL_Y).open and held_operations == closed_operations + 2,
    "the active seal is restored once the temporary pry lets go")
t.set_store_charge(2, 3, 1)
power.pass()
power.pass()
t.run_seconds(4)
assert(alarm_danger() == "hazard" and operations() == held_operations, "the hazard is still there on restart")

-- The three leaves divide the hall into four compartments. Tracer in
-- the second and fourth has to cross a lowered door to enter either gap.
assert(t.foul_room(8, HALL_Y, "co2", 2))
assert(t.foul_room(12, HALL_Y, "co2", 2))
t.run_seconds(5)
assert(tracer(8) > 0.01 and tracer(12) > 0.01, "both tracer sources are live")
assert(tracer(6) < 0.001 and tracer(10) < 0.001, "glass, heavy and edge firelocks all seal air")

-- Let the scrubber join the nearby separate hub automatically. Its local
-- controls stay available because no manual controller claimed it.
t.click(tech, 2, CHAMBER_Y, assert(t.target_at(tech, 2, CHAMBER_Y, "air_scrubber")))
t.tick()
assert(scrubber_window.value(tech, "controller") == nil, "the grille can be adjusted locally")
scrubber_window.press(tech, "filter", "plasma")
scrubber_window.press(tech, "service", "9")
scrubber_window.set(tech, "rate_lps", 200)
scrubber_window.press(tech, "on")
local plasma_before = assert(t.room_gas(ALARM_X, CHAMBER_Y)).plasma or 0
t.run_seconds(65)
local plasma_after = assert(t.room_gas(ALARM_X, CHAMBER_Y)).plasma or 0
assert(plasma_after < plasma_before * 0.1, "chamber plasma in moles: " .. plasma_before .. " to " .. plasma_after)
assert(alarm_danger() == "none", "restored air clears the stock alarm")
assert(assert(t.structure_at(ALARM_X, CHAMBER_Y)).sprite == "air_alarm_lit_n", "the alarm returns to its normal lamp")
for _, x in { FULL_X, HEAVY_X, EDGE_X } do
    local leaf = door(x, HALL_Y)
    assert(leaf.open and not leaf.moving and not leaf.latches.alarm, "clear air releases each linked firelock")
end
assert(door(OTHER_HUB_X, HALL_Y).open and not door(OTHER_HUB_X, HALL_Y).latches.alarm, "the other hub remains untouched after clear")
assert(door(BLAST_X, HALL_Y).open, "the blast door stays open through both transitions")
local open_operations = operations()
t.move(passer, "east")
t.run_seconds(1)
assert(t.pos(passer) == EDGE_X + 1, "the released face lets the crew cross")
t.run_seconds(8)
assert(tracer(6) > 0.01 and tracer(10) > 0.01, "gas spreads through the raised doors")
assert(operations() == open_operations, "repeated clear reports do not issue another open")
assert(#t.ledger_rows("disl_fault") == 0 and #t.script_errors() == 0, "the alarm and firelock programs run cleanly")

-- Firelocks sharing a doorway tile with an airlock close over both shut and
-- open airlocks, draw beneath the airlock while open and above it while shut
-- regardless of placement order, and remain clickable/pryable on either order.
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

local ORDER_AF_X, ORDER_FA_X, OPEN_AIRLOCK_X = 5, 7, 9
local SHARED_Y = 2

t.world(
    [==[(
    name: "Firelocks sharing tiles with airlocks",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [(
        rows: [
            "############",
            "#..#.g.....#",
            "#.o#.......#",
            "#g.#.......#",
            "############",
        ],
        structures: [
            (7, 3, "player_spawn", { "jobs": "captain" }),
            (1, 1, "air_alarm", { "device_link_1": "network_card", "mount": "north" }),
            (2, 3, "apc"),
            (4, 1, "apn"),
            (5, 2, "airlock"),
            (5, 2, "firelock"),
            (7, 2, "firelock"),
            (7, 2, "airlock"),
            (9, 2, "airlock", { "open": true, "bolted": true }),
            (9, 2, "firelock"),
        ],
        items: [(7, 3, "crowbar")],
        links: [
            (4, 1, 1, 1),
            (4, 1, 5, 2, (child: Some((kind: Structure, index: 1, interface: 0)))),
            (4, 1, 7, 2, (child: Some((kind: Structure, index: 0, interface: 0)))),
            (4, 1, 9, 2, (child: Some((kind: Structure, index: 1, interface: 0)))),
        ],
        conduits: [
            (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
    )],
    roof: [
        "............",
        "............",
        "............",
        "............",
        "............",
    ],
)]==],
    0
)
t.set_environment({ sink_k = 293.15, insolation = 0 })
t.set_round_flag("lunatic/tfs:breathing", false)
local inspector = t.join("captain")
t.run_seconds(6)

assert(alarm_danger() == "none", "shared-tile sensor chamber starts clear")
assert(door(ORDER_AF_X, SHARED_Y).powered and door(ORDER_AF_X, SHARED_Y).open, "firelock after airlock starts open")
assert(door(ORDER_FA_X, SHARED_Y).powered and not door(ORDER_FA_X, SHARED_Y).open, "airlock after firelock starts shut")
assert(
    door(OPEN_AIRLOCK_X, SHARED_Y).powered and door(OPEN_AIRLOCK_X, SHARED_Y).open,
    "firelock over open airlock starts open"
)
for _, x in { ORDER_AF_X, ORDER_FA_X, OPEN_AIRLOCK_X } do
    assert(
        drawn_beneath(inspector, x, SHARED_Y, "firelock", "airlock"),
        "open firelock draws beneath airlock at x=" .. x .. ": " .. drawn_stack(inspector, x, SHARED_Y)
    )
end

local shared_before = operations()
assert(t.foul_room(ALARM_X, CHAMBER_Y, "plasma", 1.0), "inject plasma into shared-tile sensor chamber")
t.run_seconds(10)
assert(alarm_danger() == "hazard", "shared-tile alarm detects plasma hazard")
assert(
    operations() == shared_before + 3,
    "firelocks close over both shut and open airlocks in either placement order"
)
assert(
    not door(ORDER_AF_X, SHARED_Y).open and door(ORDER_AF_X, SHARED_Y).latches.alarm,
    "firelock placed after shut airlock closes and latches"
)
assert(
    not door(OPEN_AIRLOCK_X, SHARED_Y).open and door(OPEN_AIRLOCK_X, SHARED_Y).latches.alarm,
    "firelock sharing tile with open airlock closes and latches"
)
for _, x in { ORDER_AF_X, ORDER_FA_X, OPEN_AIRLOCK_X } do
    assert(
        drawn_beneath(inspector, x, SHARED_Y, "airlock", "firelock"),
        "closed firelock draws above airlock at x=" .. x .. ": " .. drawn_stack(inspector, x, SHARED_Y)
    )
    assert(visible_layer(inspector, x, "firelock", "firelock_closed"), "closed firelock sprite shows at x=" .. x)
    assert(visible_layer(inspector, x, "firelock", "firelock_alarm"), "alarm lamp shows over airlock at x=" .. x)
end

-- Pry the closed firelock in BOTH placement orders: primary click when the
-- airlock was placed after the firelock, and secondary pry when the firelock
-- was placed after the airlock.
t.click(inspector, 7, 3, assert(t.target_at(inspector, 7, 3, "crowbar")))
t.run_ticks(2)
local before_pry = operations()
t.click(inspector, ORDER_FA_X, SHARED_Y, assert(t.target_at(inspector, ORDER_FA_X, SHARED_Y, "firelock")))
t.run_seconds(2)
assert(
    operations() == before_pry + 1,
    "clicking the firelock with a crowbar pries it open even when an airlock was placed after it"
)
assert(
    drawn_beneath(inspector, ORDER_FA_X, SHARED_Y, "firelock", "airlock"),
    "pried-open firelock drops back beneath the closed airlock: " .. drawn_stack(inspector, ORDER_FA_X, SHARED_Y)
)
assert(not door(ORDER_FA_X, SHARED_Y).open, "prying the firelock leaves the underlying airlock closed")

t.move(inspector, "west")
t.run_ticks(4)
assert(t.pos(inspector) == 6, "inspector steps west while remaining in reach of both doors")
t.use_item(inspector, assert(t.target_at(inspector, ORDER_AF_X, SHARED_Y, "firelock")), "secondary")
t.run_seconds(2)
assert(operations() == before_pry + 2, "secondary pry opens the firelock placed after the airlock")
assert(door(ORDER_AF_X, SHARED_Y).open, "the firelock placed after the airlock is open")
assert(
    drawn_beneath(inspector, ORDER_AF_X, SHARED_Y, "firelock", "airlock"),
    "reopened firelock drops back beneath the airlock: " .. drawn_stack(inspector, ORDER_AF_X, SHARED_Y)
)
assert(#t.ledger_rows("disl_fault") == 0 and #t.script_errors() == 0, "shared-tile firelock bench runs cleanly")
