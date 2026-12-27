-- The shuttle seat's restraint, and what draws over what on its tiles.
--
-- Tow somebody and pull-click a free seat: after tg's two-second
-- `buckle_delay` they sit in it (code/game/objects/buckling.dm:314-337), and
-- neither they nor a tow can take them off until the restraint is raised.
local clock = require("@helpers/clock")

t.world(
    [==[(
    name: "cabin",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [ "######", "#....#", "#....#", "#....#", "######" ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "medic" }),
                (2, 1, "player_spawn", { "jobs": "assistant" }),
                (2, 2, "shuttle_seat", { "dir": "east" }),
                (1, 2, "shuttle_seat"),
                (4, 2, "locker", "open"),
                (1, 3, "crate"),
                (4, 1, "utility_outlet_port"),
                (4, 1, "iv_drip"),
                (4, 1, "security_camera", { "mount": "north" }),
            ],
            items: [ (4, 1, "wrench") ],
        ),
    ],
    roof: [ "......", "......", "......", "......", "......" ],
)]==],
    0
)
local medic = t.join("medic")
local rider = t.join("assistant")
t.run_ticks(3)

local seat = assert(t.target_at(medic, 2, 2, "shuttle_seat"), "the seat is seen")
local BUCKLE_TICKS = clock.deadline_ticks(2.0) + 2

local function row(id: string): SpecActionDescriptor?
    for _, hint in t.action_hints(medic, seat) do
        if hint.id == id then
            return hint
        end
    end
    return nil
end

local function seat_state(): string?
    return assert(t.structure_at(2, 2)).state
end

local function stands_at(who: number, x: number, y: number, why: string): ()
    local at_x, at_y = t.pos(who)
    assert(at_x == x and at_y == y, `{why}: at {at_x},{at_y}`)
end

local function walk(who: number, direction: "north" | "south" | "east" | "west"): ()
    t.move(who, direction)
    t.run_ticks(8)
end

-- ---- the row is there for a tow, and only then ----------------------
assert(row("buckle") == nil, "nobody in tow, nobody to buckle")
t.pull(medic, 2, 1, t.body_target(medic, rider))
t.run_ticks(2)
local buckle = assert(row("buckle"), "somebody in tow may be buckled in")
assert(buckle.gesture == "ctrl_primary" and buckle.available, "on the pull click")
assert(buckle.implement ~= nil, "pictured with who is in tow")

-- ---- the pull click buckles them in ---------------------------------
t.pull(medic, 2, 2, seat)
t.run_ticks(2)
stands_at(rider, 2, 1, "the wait comes first")
t.run_ticks(BUCKLE_TICKS)
stands_at(rider, 2, 2, "the rider is in the seat")
assert(seat_state() == "occupied", "and the seat knows it")
assert(assert(t.body(rider)).posture == "standing", "sitting is no lying down")
assert(t.seen(medic, rider).facing == "east", "facing the way the seat does")
assert(#t.ledger_rows("PullEnded") == 1, "the tow is over")

-- The armrest and the lowered restraint close in front of the sitter.
local function drawn_order(x: number, y: number): (string) -> number
    local order = t.drawn_at(medic, x, y)
    return function(name: string): number
        return assert(table.find(order, name), `{name} is not drawn: {table.concat(order, " < ")}`)
    end
end
local on_seat = t.drawn_at(medic, 2, 2)
assert(#on_seat == 2 and on_seat[2] == "passenger jump seat", `the restraint is in front: {table.concat(on_seat, " < ")} / {table.concat(t.layers(medic, seat), " ")}`)
local layers = t.layers(medic, seat)
assert(table.find(layers, "shuttle_seat_front_e") ~= nil, table.concat(layers, " "))
assert(table.find(layers, "shuttle_seat_up_e") == nil, table.concat(layers, " "))

-- ---- the hold -------------------------------------------------------
walk(rider, "east")
stands_at(rider, 2, 2, "a buckled rider does not walk")
walk(rider, "west")
assert(t.seen(medic, rider).facing == "east", "nor turns in the seat")
local function climb_crate(): ()
    t.messages(rider)
    t.use_item(rider, assert(t.target_at(rider, 1, 3, "crate")), "alt_primary")
    t.run_seconds(4)
end
climb_crate()
stands_at(rider, 2, 2, "nor climbs out")
assert(table.concat(t.messages(rider), " "):find("strapped down", 1, true) ~= nil, "and is told why")
assert(row("buckle") == nil, "a taken seat offers nothing")
t.pull(medic, 2, 2, t.body_target(medic, rider))
t.run_ticks(2)
walk(medic, "south")
walk(medic, "south")
stands_at(rider, 2, 2, "nor is towed off")
assert(#t.ledger_rows("PullStarted") == 1, "nobody gets a grip on them")

-- ---- the restraint goes up ------------------------------------------
t.click(rider, 2, 2, assert(t.target_at(rider, 2, 2, "shuttle_seat")))
t.run_ticks(2)
assert(seat_state() == "empty", "the sitter lets themselves out")
walk(rider, "east")
stands_at(rider, 3, 2, "and walks")

-- ---- dragging yourself on takes no wait -----------------------------
t.drag(rider, 3, 2, t.body_target(rider, rider), 2, 2, assert(t.target_at(rider, 2, 2, "shuttle_seat")))
t.run_ticks(3)
stands_at(rider, 2, 2, "seated at once")
assert(seat_state() == "occupied")

-- ---- a thing in the deck lies under everything on it ----------------
walk(medic, "north")
local on_deck = drawn_order(4, 1)
assert(on_deck("utility outlet port") < on_deck("wrench"), "a thing lies on the port")
assert(on_deck("wrench") < on_deck("security camera"), "the camera hangs over all of it")
-- One rank with the standing furniture would put the port, which was there
-- first, over it, and over a body stepping off to the row above.
assert(on_deck("utility outlet port") < on_deck("IV drip"), "a port in the deck covers nothing")

-- ---- a wait never pulls somebody out of another seat -----------------
walk(medic, "north")
t.click(rider, 2, 2, assert(t.target_at(rider, 2, 2, "shuttle_seat")))
t.run_ticks(2)
walk(rider, "north")
stands_at(medic, 1, 1, "beside both seats")
stands_at(rider, 2, 1, "and beside the medic")
t.drag(medic, 2, 1, t.body_target(medic, rider), 2, 2, seat)
t.run_ticks(4)
local other = assert(t.target_at(rider, 1, 2, "shuttle_seat"))
t.drag(rider, 2, 1, t.body_target(rider, rider), 1, 2, other)
t.run_ticks(BUCKLE_TICKS)
stands_at(rider, 1, 2, "they sat down elsewhere meanwhile and stay there")
assert(seat_state() == "empty" and assert(t.structure_at(1, 2)).state == "occupied")

-- ---- a tow trailing behind is not traded for the closet -------------
t.click(rider, 1, 2, other)
t.run_ticks(2)
t.pull(medic, 1, 2, t.body_target(medic, rider))
t.tick()
walk(medic, "east")
walk(medic, "east")
stands_at(rider, 2, 1, "a step short of the locker")
t.messages(medic)
local let_go = #t.ledger_rows("PullEnded")
t.pull(medic, 4, 2, assert(t.target_at(medic, 4, 2, "locker")))
t.run_ticks(2)
assert(table.concat(t.messages(medic), " "):find("right beside it first", 1, true) ~= nil, "told why")
assert(#t.ledger_rows("PullEnded") == let_go, "and still has them")

-- ---- a sitter who is no more leaves the seat free -------------------
t.drag(rider, 2, 1, t.body_target(rider, rider), 2, 2, assert(t.target_at(rider, 2, 2, "shuttle_seat")))
t.run_ticks(3)
assert(seat_state() == "occupied")
t.staff_edit({ Move = { target = t.body_id(rider), pos = { x = 3, y = 3, z = 0 } } })
t.run_ticks(3)
stands_at(rider, 3, 3, "carried off")
assert(seat_state() == "empty", "the seat lets go by itself")
walk(rider, "west")
stands_at(rider, 2, 3, "and so does the hold")
climb_crate()
stands_at(rider, 1, 3, "a free rider climbs the same crate")

assert(#t.script_errors() == 0, "no script errors")
