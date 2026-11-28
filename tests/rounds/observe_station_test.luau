-- Staff with Control leave their body for an observer and come back, in
-- Space Station (content/lib/observe.luau). A disconnect while observing
-- changes nothing: the reconnect finds the observer and is offered the
-- way back, which still leads to the waiting body.
local ui_controls = require("@helpers/ui_controls")

local COUNTDOWN = 120
local PROFILE = string.format("%064x", 4102)

local function script_seats(): number
    local count = 0
    for _, row in ipairs(t.ledger_rows("MindSeated")) do
        if row.actor.kind == "script" and row.left ~= nil then
            count += 1
        end
    end
    return count
end

t.world(
    [==[(
    name: "observer bay",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "######",
            ],
            structures: [(1, 1, "player_spawn"), (3, 1, "player_spawn")],
        ),
    ],
)]==],
    7,
    "space_station"
)

local staff = t.connect(PROFILE)
assert(t.staff_grant(staff, "control"), "control is a staff permission")
t.disconnect(staff)
staff = t.connect(PROFILE)
assert(t.prepare(staff, { name = "Grace Hopper", choices = { ranked = { "engineer" }, fallback = false } }))
assert(t.ready(staff))
t.preparation_steps(COUNTDOWN * t.tick_hz())
assert(t.round_status().phase == "playing", "the cohort is admitted")
assert(assert(t.body(staff)).plan == "human", "staff start in their own body")

ui_controls.press(staff, "/action/0")
t.run_ticks(4)
assert(assert(t.body(staff)).plan == "observer", "staff now ride the observer")

-- Gone and back: still observing, and offered the way home.
t.disconnect(staff)
t.run_ticks(4)
staff = t.connect(PROFILE)
t.run_ticks(4)
assert(assert(t.body(staff)).plan == "observer", "the reconnect finds the observer")
assert(t.ui(staff, "observe") ~= nil, "and the document again")

ui_controls.press(staff, "/action/0")
t.run_ticks(4)
local body = assert(t.body(staff))
assert(body.plan == "human" and body.animate, "back in the living body they left")
assert(script_seats() == 2, "out and back are two seats")
assert(#t.ledger_rows("MobDespawned") == 1, "and the observer is removed")

-- Revoked while observing, the left body destroyed: the sweep stops the
-- observer, a dead player's state. The lobby respawn leaves it unridden,
-- and the next sweep removes it.
local left_id = t.body_id(staff)
ui_controls.press(staff, "/action/0")
t.run_ticks(4)
assert(assert(t.body(staff)).plan == "observer", "out again")
assert(t.destroy(left_id) == nil, "the left body is removed")
assert(t.staff_grant(staff, "observe"), "observe replaces control")
t.run_seconds(3)
assert(t.ui(staff, "observe") == nil, "the panel is gone")
local retired_observer = assert(t.body(staff))
assert(retired_observer.plan == "observer" and not retired_observer.animate, "the observer stopped")
local retired_observer_id = t.body_id(staff)
t.respawn(staff)
t.ui_press(staff, "job/engineer")
t.run_seconds(3)
local fresh_after_retire = assert(t.body(staff))
assert(fresh_after_retire.plan == "human" and fresh_after_retire.animate, "the lobby gave a fresh life")
assert(t.staff_grant(staff, "control"), "control again")

-- A stopped observer stays seated through disconnect and reconnect. The
-- sweep keeps it while the Mind still rides it; a real respawn releases it.
t.disconnect(staff)
staff = t.connect(PROFILE)
t.run_ticks(4)
local home = t.body_id(staff)
ui_controls.press(staff, "/action/0")
t.run_ticks(4)
assert(assert(t.body(staff)).plan == "observer", "out a third time")
assert(t.destroy(home) == nil, "the left body is removed")
assert(t.staff_grant(staff, "observe"), "observe replaces control")
t.run_seconds(3)
local revoked_observer = assert(t.body(staff))
assert(revoked_observer.plan == "observer" and not revoked_observer.animate, "the observer stopped")
local stopped_id = t.body_id(staff)
t.disconnect(staff)
t.run_seconds(3)
staff = t.connect(PROFILE)
t.run_ticks(4)
assert(t.body_id(staff) == stopped_id, "the reconnect stays seated in the stopped observer")
assert(
    assert(t.body(staff)).plan == "observer" and not assert(t.body(staff)).animate,
    "a stopped observer is still the body's seat"
)
assert(t.ui(staff, "observe") == nil, "revocation leaves no observer panel")
t.run_seconds(3)
local still_seated = assert(t.body(staff))
assert(
    t.body_id(staff) == stopped_id and still_seated.plan == "observer" and not still_seated.animate,
    "a sweep keeps the occupied observer present and stopped"
)

-- Only releasing the seated Mind makes that observer eligible for cleanup.
t.respawn(staff)
t.ui_press(staff, "job/engineer")
t.run_ticks(4)
local fresh_after_reconnect = assert(t.body(staff))
assert(fresh_after_reconnect.plan == "human" and fresh_after_reconnect.animate, "the staff respawn creates a living body")
assert(t.body_id(staff) ~= stopped_id, "respawn releases the observer body")
t.run_seconds(4)
assert(script_seats() == 4, "reconnect and respawn need no extra observer seat")
assert(#t.ledger_rows("ScriptEffectRefused") == 0, "no effect was refused")
assert(#t.script_errors() == 0, "no handler raised")
assert(t.destroy(retired_observer_id) == "gone", "the first empty observer was swept before the probe")
assert(t.destroy(stopped_id) == "gone", "the reconnected empty observer was swept before the probe")
