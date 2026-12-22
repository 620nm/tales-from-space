-- observe_station_test pins seating, reconnection and retirement. This spec
-- pins the active observer's lens, wall passage, action limits and panel.
local ui_controls = require("@helpers/ui_controls")

local MAP = [==[(
    name: "observer lens bay",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#...#...#",
                "#...#...#",
                "#...#...#",
                "#########",
            ],
            conduits: [
                (x: 1, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "player_spawn", { "jobs": "engineer" }),
                (3, 1, "player_spawn", { "jobs": "assistant" }),
                (5, 2, "player_spawn", { "jobs": "medic" }),
                (1, 1, "airlock"),
                (1, 3, "pump"),
                (2, 3, "crate"),
                (3, 3, "apn"),
            ],
            items: [(2, 1, "crowbar")],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==]

local COUNTDOWN = 120
local STAFF_PROFILE = string.format("%064x", 4181)
local NEAR_PROFILE = string.format("%064x", 4182)
local FAR_PROFILE = string.format("%064x", 4183)

local function pump_state(): string
    local pump = assert(t.structure_at(1, 3), "the test pump is missing")
    return assert(pump.state, "the test pump has no state")
end

t.world(MAP, 7, "space_station")
local staff = t.connect(STAFF_PROFILE)
assert(t.staff_grant(staff, "control"), "control is a staff permission")
t.disconnect(staff)
staff = t.connect(STAFF_PROFILE)
local nearby = t.connect(NEAR_PROFILE)
local behind_wall = t.connect(FAR_PROFILE)

assert(t.prepare(staff, { name = "Lens Staff", choices = { ranked = { "engineer" }, fallback = false } }))
assert(t.prepare(nearby, { name = "Nearby Crew", choices = { ranked = { "assistant" }, fallback = false } }))
assert(t.prepare(behind_wall, { name = "Far Crew", choices = { ranked = { "medic" }, fallback = false } }))
for _, player in ipairs({ staff, nearby, behind_wall }) do
    assert(t.ready(player))
end
t.preparation_steps(COUNTDOWN * t.tick_hz())
assert(t.round_status().phase == "playing", "the crew is admitted")

local left_body = t.body_id(staff)
local pump = assert(t.target_at(staff, 1, 3, "pump"), "the pump is in reach")
t.click(staff, 1, 3, pump)
t.tick()
assert(t.ui(staff) ~= nil, "a living body opens the valid machine screen")
assert(pump_state() == "off", "the pump starts off")
ui_controls.toggle(staff, "on")
t.run_ticks(2)
assert(pump_state() == "running", "a living body can press the machine screen")
ui_controls.press(staff, "/action/0")
t.run_ticks(4)
assert(assert(t.body(staff)).plan == "observer", "staff now ride the observer")

local observer_id = t.body_id(staff)
local far_body_id = t.body_id(behind_wall)
-- Forced red: removing `concealed = true` sends the observer row to nearby crew.
assert(t.seen(nearby, observer_id).kind == "unseen", "ordinary crew are never sent the concealed observer")
assert(t.seen(staff, far_body_id).kind ~= "unseen", "the observer sees crew behind a wall")

local door = assert(t.door_at(1, 1), "the adjacent airlock is a valid target")
assert(not door.open, "the airlock starts shut")
t.click(staff, 1, 1, assert(t.target_at(staff, 1, 1, "airlock")))
t.tick()
assert(not assert(t.door_at(1, 1)).open, "the observer cannot open a door")
t.click(staff, 2, 1, assert(t.target_at(staff, 2, 1, "crowbar")))
t.tick()
assert(t.item_at(2, 1, "crowbar") ~= nil, "the observer leaves the crowbar on the floor")
local pulls_before = #t.ledger_rows("PullStarted")
t.pull(staff, 2, 3, assert(t.target_at(staff, 2, 3, "crate")))
t.tick()
assert(#t.ledger_rows("PullStarted") == pulls_before, "the observer cannot pull a valid target")
-- Seating closes the crew body's machine window. The observer cannot reopen it.
t.click(staff, 1, 3, assert(t.target_at(staff, 1, 3, "pump")))
t.tick()
assert(t.ui(staff) == nil, "the observer cannot open the machine screen")
assert(pump_state() == "running", "the observer's click leaves the machine unchanged")

for _ = 1, 4 do
    t.move(staff, "east")
    t.run_ticks(4)
end
local observer_x, observer_y = t.pos(staff)
assert(observer_x == 5 and observer_y == 2, "the observer walks through the wall to the far room")

-- The same wall stops a walking crewman: the observer plan rides the
-- pack's `spectator` crossing, an ordinary body the `walk` row.
t.move(nearby, "east")
t.run_ticks(4)
local nearby_x, nearby_y = t.pos(nearby)
assert(nearby_x == 3 and nearby_y == 1, "the wall stops the crewman the observer crossed")

ui_controls.press(staff, "/action/0")
t.run_ticks(4)
assert(t.body_id(staff) == left_body, "the participant observe panel returns staff to their body")
t.ui_close(staff)
t.tick()
ui_controls.press(staff, "/action/0")
t.run_ticks(4)
assert(assert(t.body(staff)).plan == "observer", "staff can return to the observer")

assert(t.destroy(left_body) == nil, "the body left behind is removed")
assert(t.staff_grant(staff, "observe"), "observe replaces control")
t.run_seconds(3)
local retired = assert(t.body(staff))
assert(retired.plan == "observer" and not retired.animate, "the revoked observer is stopped")
-- The retired lens is ordinary sight; retaining `drift` keeps this row visible.
assert(t.seen(staff, far_body_id).kind == "unseen", "the retired observer no longer sees through the wall")
assert(t.ui(staff, "observe") == nil, "retirement closes the observer panel")
assert(#t.script_errors() == 0, "observer handlers run cleanly")
