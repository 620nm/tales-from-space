-- observe_station_test pins seating, reconnection and retirement. This spec
-- pins the active observer's view and the stopped body's visible view change.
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
                "#..#....#",
                "#########",
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "engineer" }),
                (2, 1, "player_spawn", { "jobs": "assistant" }),
                (5, 1, "player_spawn", { "jobs": "medic" }),
            ],
        ),
    ],
)]==]

local COUNTDOWN = 120
local STAFF_PROFILE = string.format("%064x", 4181)
local NEAR_PROFILE = string.format("%064x", 4182)
local FAR_PROFILE = string.format("%064x", 4183)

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
ui_controls.press(staff, "/action/0")
t.run_ticks(4)
assert(assert(t.body(staff)).plan == "observer", "staff now ride the observer")

local observer_id = t.body_id(staff)
local far_body_id = t.body_id(behind_wall)
-- Forced red: removing `concealed = true` sends the observer row to nearby crew.
assert(t.seen(nearby, observer_id).kind == "unseen", "ordinary crew are never sent the concealed observer")
assert(t.seen(staff, far_body_id).kind ~= "unseen", "the observer sees crew behind a wall")

assert(t.destroy(left_body) == nil, "the body left behind is removed")
assert(t.staff_grant(staff, "observe"), "observe replaces control")
t.run_seconds(3)
local retired = assert(t.body(staff))
assert(retired.plan == "observer" and not retired.animate, "the revoked observer is stopped")
-- The retired lens is ordinary sight; retaining `drift` keeps this row visible.
assert(t.seen(staff, far_body_id).kind == "unseen", "the retired observer no longer sees through the wall")
assert(t.ui(staff, "observe") == nil, "retirement closes the observer panel")
assert(#t.script_errors() == 0, "observer handlers run cleanly")
