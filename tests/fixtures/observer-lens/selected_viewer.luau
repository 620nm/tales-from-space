-- The copied pack test switches one viewer to a lens that sees concealed bodies.
local ui_controls = require("@helpers/ui_controls")

t.world(
    [==[(
    name: "observer lens fixture",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [ "#####", "#...#", "#...#", "#...#", "#####" ],
            structures: [(2, 2, "player_spawn")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7,
    "free_build"
)

local selected = t.join()
local other = t.join()
local staff = t.connect(string.format("%064x", 9601))
assert(t.staff_grant(staff, "control"), "control is a staff permission")
t.disconnect(staff)
staff = t.connect(string.format("%064x", 9601))
t.tick()

local selected_x, selected_y = t.pos(selected)
local other_x, other_y = t.pos(other)
assert(selected_x == 2 and selected_y == 2 and other_x == 2 and other_y == 2,
    string.format("both viewers start at the spawn: (%d, %d) and (%d, %d)", selected_x, selected_y, other_x, other_y))
assert(t.ui(staff, "observe") ~= nil, "staff with Control are offered the observer")
ui_controls.press(staff, "/action/0")
t.run_ticks(4)
assert(assert(t.body(staff)).plan == "observer", "staff now ride the observer")

local observer = t.body_id(staff)
-- Forced red: removing concealment, or revealing the row early, breaks this baseline.
local selected_before = t.seen(selected, observer)
local other_before = t.seen(other, observer)
assert(selected_before.kind == "unseen" and #selected_before.layers == 0, "the selected viewer starts blind")
assert(other_before.kind == "unseen" and #other_before.layers == 0, "the unselected viewer starts blind")

t.move(selected, "west")
t.run_seconds(2)
local marker_x, marker_y = t.pos(selected)
local moved_body = assert(t.body(selected))
assert(marker_x == 1 and marker_y == 2,
    string.format("the viewer reaches the lens marker: (%d, %d), controllable=%s, animate=%s",
        marker_x, marker_y, tostring(moved_body.controllable), tostring(moved_body.animate)))
-- Forced red: omitting the granted lens write leaves the selected viewer blind.
assert(t.seen(selected, observer).kind ~= "unseen", "the selected viewer sees the concealed observer")
assert(t.seen(other, observer).kind == "unseen", "the unselected viewer still cannot see it")

t.move(selected, "south")
t.run_seconds(2)
local _, clear_y = t.pos(selected)
assert(clear_y == 3, "the viewer leaves the lens marker")
-- Forced red: omitting the lens reset leaks the observer after the viewer leaves.
assert(t.seen(selected, observer).kind == "unseen", "leaving the marker withdraws the selected view")
assert(t.seen(other, observer).kind == "unseen", "the other viewer remains blind")
assert(#t.script_errors() == 0, "the observer handlers run cleanly")
