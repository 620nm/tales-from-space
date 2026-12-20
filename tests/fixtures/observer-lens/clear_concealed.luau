-- The copied pack test clears and restores the observer's concealed body fact.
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

local other = t.join()
local actor = t.join()
local staff = t.connect(string.format("%064x", 9602))
assert(t.staff_grant(staff, "control"), "control is a staff permission")
t.disconnect(staff)
staff = t.connect(string.format("%064x", 9602))
t.tick()

local other_x, other_y = t.pos(other)
local actor_x, actor_y = t.pos(actor)
assert(actor_x == 2 and actor_y == 2 and other_x == 2 and other_y == 2,
    string.format("both viewers start at the spawn: (%d, %d) and (%d, %d)", actor_x, actor_y, other_x, other_y))
assert(t.ui(staff, "observe") ~= nil, "staff with Control are offered the observer")
ui_controls.press(staff, "/action/0")
t.run_ticks(4)
assert(assert(t.body(staff)).plan == "observer", "staff now ride the observer")

local observer = t.body_id(staff)
-- Forced red: clearing concealment before the actor arrives fails this baseline.
local other_before = t.seen(other, observer)
local actor_before = t.seen(actor, observer)
assert(other_before.kind == "unseen" and #other_before.layers == 0, "the first viewer starts blind")
assert(actor_before.kind == "unseen" and #actor_before.layers == 0, "the second viewer starts blind")

t.move(actor, "east")
t.run_seconds(2)
local marker_x, marker_y = t.pos(actor)
local moved_body = assert(t.body(actor))
assert(marker_x == 3 and marker_y == 2,
    string.format("the viewer reaches the conceal marker: (%d, %d), controllable=%s, animate=%s",
        marker_x, marker_y, tostring(moved_body.controllable), tostring(moved_body.animate)))
-- Forced red: omitting the concealed=false write leaves both viewers blind.
assert(t.seen(other, observer).kind ~= "unseen", "clearing concealment reaches the first viewer")
assert(t.seen(actor, observer).kind ~= "unseen", "clearing concealment reaches every viewer in range")

t.move(actor, "south")
t.run_seconds(2)
local _, clear_y = t.pos(actor)
assert(clear_y == 3, "the viewer leaves the conceal marker")
-- Forced red: omitting the concealed=true reversal keeps the observer visible.
assert(t.seen(other, observer).kind == "unseen", "restored concealment withdraws the first view")
assert(t.seen(actor, observer).kind == "unseen", "restored concealment withdraws every view")
assert(#t.script_errors() == 0, "the observer handlers run cleanly")
