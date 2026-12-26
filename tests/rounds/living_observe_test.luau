-- Living players can change their view without leaving their body or gaining
-- the wide sight and control of the existing staff observer.
local clock = require("@helpers/clock")
local seat_rows = require("@helpers/seat_rows")
local ui_controls = require("@helpers/ui_controls")

type Dict = { [string]: any }

local function as_dict(value: any): Dict?
    return if type(value) == "table" then value else nil
end

local function note_key(player: number): string?
    local state = as_dict(t.ui(player, "ghost"))
    local data = if state ~= nil then as_dict(state.data) else nil
    local note = if data ~= nil then as_dict(data.note) else nil
    local keyed = if note ~= nil then as_dict(note.keyed) else nil
    local ref = if keyed ~= nil then as_dict(keyed.reference) else nil
    return if ref ~= nil and type(ref.pack) == "string" then ref.pack else nil
end

local function press(player: number): ()
    ui_controls.press(player, "/action/0")
    t.run_ticks(4)
end

local function step(player: number, dir: "north" | "south" | "east" | "west", count: number): ()
    for _ = 1, count do
        t.move(player, dir)
        t.run_ticks(12)
    end
end

local function world(mode: string): ()
    t.world(
        [==[ (
        name: "living observation",
        legend: {
            '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
            '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        },
        levels: [(
            rows: [
                "#########",
                "#...#...#",
                "#...#...#",
                "#...#...#",
                "#.......#",
                "#########",
            ],
            structures: [
                (1, 1, "player_spawn"),
                (1, 2, "crate"),
            ],
            items: [(2, 1, "toolbox")],
        )],
        roof: [
            ".........",
            ".........",
            ".........",
            ".........",
            ".........",
            ".........",
        ],
    )]==],
        7,
        mode
    )
end

world("free_build")
local living = t.join()
local visible = t.join()
local hidden = t.join()
t.run_seconds(3)
step(visible, "east", 1)
step(hidden, "east", 1)
step(hidden, "south", 3)
step(hidden, "east", 5)
step(hidden, "north", 3)
local home = t.body_id(living)
local home_x, home_y = t.pos(living)
assert(t.ui(living, "ghost") ~= nil, "a living player gets the opt-in panel")
assert(t.ui(living, "observe") == nil, "living observation does not offer staff controls")
assert(note_key(living) == "lunatic/tfs:ghost.living", "the participant document uses the localized living note")

local before = #t.ledger_rows("BodySpawned")
press(living)
local spawned = #t.ledger_rows("BodySpawned") - before
assert(spawned == 1, string.format("one observer is spawned (got %d, panel %s)",
    spawned, tostring(note_key(living))))
assert(assert(t.body(living)).plan == "room_observer", "the narrow observer seats the same player")
assert(not assert(t.body(living)).controllable, "the observer body cannot be controlled")
assert(t.body_id(living) ~= home, "the original body stays behind")
local observer_x, observer_y = t.pos(living)
assert(observer_x == home_x and observer_y == home_y, "the observer starts on the body's exact tile")
assert(t.body_target(living, visible) ~= nil, "ordinary sight reaches the room")
assert(t.seen(living, hidden).kind == "unseen", "a wall blocks the other room")
assert(t.seen(visible, living).kind == "unseen", "the observer remains concealed from others")
t.messages(living)
t.say(visible, "room check")
t.run_ticks(2)
assert(
    table.concat(t.messages(living), "\n"):find("room check", 1, true) ~= nil,
    "ordinary hearing reaches the immobile room observer"
)

t.move(living, "south")
t.run_ticks(4)
local still_x, still_y = t.pos(living)
assert(still_x == observer_x and still_y == observer_y, "the observer cannot steer")
local crate = assert(t.target_at(living, 1, 2, "crate"), "ordinary sight sees the adjacent crate")
t.click(living, 1, 2, crate)
t.tick()
assert(assert(t.structure_at(1, 2)).state == "closed", "the observer cannot use the world")

local seats_before_return = seat_rows.script_seats()
local return_control = ui_controls.node(living, "/action/0").id
t.ui_press(living, return_control)
assert(not pcall(function()
    t.ui_press(living, return_control)
end), "a pending return withdraws the original control")
t.run_ticks(4)
assert(assert(t.body(living)).plan == "human", "the Mind returns to its body")
assert(t.body_id(living) == home, "return uses the same character body")
assert(seat_rows.script_seats() == seats_before_return + 1, "a repeated return press queues only one seat")
local returned_x, returned_y = t.pos(living)
assert(returned_x == home_x and returned_y == home_y, "the body never moved")
press(living)
assert(assert(t.body(living)).plan == "room_observer", "the living player may leave again")
assert(t.destroy(home) == nil, "the prior body may be lost during observation")
t.run_seconds(3)
local missing_prior_trip = assert(t.body(living))
assert(missing_prior_trip.plan == "room_observer" and not missing_prior_trip.animate, "a missing prior follows the dead-body path")
assert(t.ui(living, "ghost") == nil, "a missing prior does not upgrade to the wide ghost view")
t.respawn(living)
t.run_seconds(3)
assert(assert(t.body(living)).plan == "human", "the normal respawn path supplies a fresh body")
press(living)
assert(assert(t.body(living)).plan == "room_observer", "the respawned player may observe again")
assert(#t.ledger_rows("ScriptEffectRefused") == 0, "seating and return are accepted")
assert(#t.script_errors() == 0, "ordinary living observation has no handler errors")

-- A prior body can die during the trip while it still exists on the map.
world("free_build")
local observing = t.join()
local attacker = t.join()
t.run_seconds(3)
step(attacker, "east", 1)
local injured_prior_id = t.body_id(observing)
local prior_x, prior_y = t.pos(observing)
local prior_target = t.body_target(attacker, observing)
local toolbox = assert(t.target_at(attacker, 2, 1, "toolbox"), "the attacker sees the toolbox")
t.click(attacker, 2, 1, toolbox)
t.run_ticks(2)
t.set_health(observing, { burn = 195 })
assert(assert(t.body(observing)).animate, "the injured prior body is alive before the trip")
press(observing)
assert(assert(t.body(observing)).plan == "room_observer", "the injured player can observe")
local trip_body = t.body_id(observing)
t.click(attacker, prior_x, prior_y, prior_target)
t.run_seconds(3)
local prior_dead = false
for _, body in t.bodies_at(prior_x, prior_y) do
    if body.id == injured_prior_id then
        prior_dead = not body.animate
    end
end
assert(prior_dead, "the attack killed the prior body and left it on the map")
assert(t.body_id(observing) == trip_body, "the player stays in the observer body")
assert(not assert(t.body(observing)).animate, "the narrow observer retires when the prior body dies")
assert(t.ui(observing, "ghost") == nil, "there is no return action or wide ghost view")
assert(#t.script_errors() == 0, "retiring after a death has no handler errors")

-- A physically contained body has no direct tile and cannot spawn an observer.
t.world(
    [==[ (
    name: "contained living observation",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: ["#######", "#.....#", "#.....#", "#.....#", "#######"],
        structures: [(2, 2, "player_spawn"), (3, 2, "locker")],
    )],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
) ]==], 0, "free_build")
local contained = t.join()
t.run_ticks(3)
local contained_id = t.body_id(contained)
local from_x, from_y = t.pos(contained)
local locker = assert(t.target_at(contained, 3, 2, "locker"), "the locker is visible")
t.click(contained, 3, 2, locker)
t.tick()
assert(assert(t.structure_at(3, 2)).state == "open", "the locker opens")
local open_locker = assert(t.target_at(contained, 3, 2, "locker"), "the open locker is visible")
t.drag(contained, from_x, from_y, t.body_target(contained, contained), 3, 2, open_locker)
t.run_ticks(clock.deadline_ticks(4.0) + 3)
assert(assert(t.structure_at(3, 2)).state == "closed", "the locker shuts on the entrant")
assert(#t.bodies_at(from_x, from_y) == 0, "the contained body has no outside tile")
assert(t.body_id(contained) == contained_id, "the body remains contained")
assert(t.ui(contained, "ghost") ~= nil, "the living opt-in remains available")
local bystander = t.join()
local room_viewer = t.join()
t.run_ticks(3)
assert(t.seen(bystander, contained).kind == "unseen", "the contained body has no outside view")
local contained_spawns = #t.ledger_rows("BodySpawned")
press(contained)
assert(t.body_id(contained) == contained_id, "a contained body is not replaced")
assert(#t.ledger_rows("BodySpawned") == contained_spawns, "a contained body cannot spawn an observer")
press(room_viewer)
assert(assert(t.body(room_viewer)).plan == "room_observer", "another living player can observe the room")
assert(t.seen(room_viewer, contained).kind == "unseen", "the concealed occupant stays hidden from the observer")
assert(#t.script_errors() == 0, "a missing direct tile is refused without a handler error")

-- Space Station keeps the Mind seated in its observer across a reconnect.
world("space_station")
local profile = string.format("%064x", 4103)
local reconnecting = t.connect(profile)
assert(t.prepare(reconnecting, { name = "Grace Hopper", choices = { ranked = { "engineer" }, fallback = false } }))
assert(t.ready(reconnecting))
t.preparation_steps(120 * t.tick_hz())
assert(t.round_status().phase == "playing", "the cohort is admitted")
assert(assert(t.body(reconnecting)).plan == "human", "the participant starts in their own body")
local prior_id = t.body_id(reconnecting)
local named_before_offline = #t.ledger_rows("mind_named")
local refused_before_offline = #t.ledger_rows("ScriptEffectRefused")
t.disconnect(reconnecting)
t.run_seconds(3)
assert(
    #t.ledger_rows("ScriptEffectRefused") == refused_before_offline,
    "the first living observation sweep does not refuse an offline participant"
)
reconnecting = t.connect(profile)
t.run_ticks(4)
assert(t.body_id(reconnecting) == prior_id, "the offline interval keeps the participant's body")
assert(
    #t.ledger_rows("mind_named") == named_before_offline,
    "the offline interval resumes the existing Mind"
)
assert(note_key(reconnecting) == "lunatic/tfs:ghost.living", "reconnect offers the living observation panel")
press(reconnecting)
assert(assert(t.body(reconnecting)).plan == "room_observer", "living observation starts in Space Station")
local observer_id = t.body_id(reconnecting)
local named_before_reconnect = #t.ledger_rows("mind_named")
t.disconnect(reconnecting)
t.run_ticks(4)
reconnecting = t.connect(profile)
t.run_ticks(4)
assert(t.body_id(reconnecting) == observer_id, "reconnect keeps the observer seat")
assert(
    #t.ledger_rows("mind_named") == named_before_reconnect,
    "reconnect resumes the existing Mind instead of minting a fresh one"
)
assert(t.ui(reconnecting, "crew") ~= nil, "reconnect reopens the crew join document")
assert(t.ui(reconnecting, "ghost") ~= nil, "reconnect offers the return action")
press(reconnecting)
assert(t.body_id(reconnecting) == prior_id, "the reconnect returns to the same prior body")
assert(assert(t.body(reconnecting)).plan == "human", "the prior body remains living")
assert(#t.script_errors() == 0, "reconnect has no handler errors")

-- A player who gains Control vacates a living trip slot. Adjacent seated
-- players keep separate return offers across the next policy sweeps.
world("free_build")
local control_profile = string.format("%064x", 4107)
local first = t.connect(control_profile)
local left = t.join()
local right = t.join()
t.run_seconds(3)
local left_id, right_id = t.body_id(left), t.body_id(right)
press(left)
press(right)
assert(assert(t.body(left)).plan == "room_observer")
assert(assert(t.body(right)).plan == "room_observer")
assert(t.staff_grant(first, "control"))
t.disconnect(first)
first = t.connect(control_profile)
t.run_seconds(5)
assert(t.ui(first, "observe") ~= nil, "Control has its own panel")
assert(t.ui(left, "observe") == nil and t.ui(right, "observe") == nil, "neither neighbor inherits Control")
press(right)
assert(t.body_id(right) == right_id, "the later Mind returns to its own body")
assert(assert(t.body(left)).plan == "room_observer", "the earlier Mind still observes")
press(left)
assert(t.body_id(left) == left_id, "the earlier Mind keeps its own return")
-- Rejoining the offers puts the first Mind behind both neighbors.
-- A different Mind in the expected slot must not reopen their panels.
assert(t.ui(left, "ghost") ~= nil, "left's Ghost panel is open before closing it")
t.ui_close(left, "ghost")
t.run_ticks(2)
assert(t.ui(left, "ghost") == nil, "the earlier player closes their Ghost panel")
assert(t.staff_grant(first, "observe"))
t.run_seconds(5)
assert(note_key(first) == "lunatic/tfs:ghost.living", "the former controller gets a living offer")
assert(t.ui(left, "ghost") == nil, "a different Mind rejoining leaves a closed panel alone")
assert(#t.script_errors() == 0, "mixed observation grants have no handler errors")
