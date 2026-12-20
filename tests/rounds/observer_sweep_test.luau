local ui_controls = require("@helpers/ui_controls")

local COUNTDOWN = 120
local STAFF_PROFILE = string.format("%064x", 4103)
local ATTACKER_PROFILE = string.format("%064x", 4104)

local function received(player: number, text: string): number
    local count = 0
    for _, message in ipairs(t.messages(player)) do
        if message:find(text, 1, true) ~= nil then
            count += 1
        end
    end
    return count
end

local function body_animate_at(id: number, x: number, y: number): boolean?
    for _, body in t.bodies_at(x, y) do
        if body.id == id then
            return body.animate
        end
    end
    return nil
end

t.world(
    [==[(
    name: "observer sweep",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [ "#####", "#...#", "#####" ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "engineer" }),
                (2, 1, "player_spawn", { "jobs": "assistant" }),
            ],
            items: [ (2, 1, "toolbox") ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7,
    "space_station"
)

local staff = t.connect(STAFF_PROFILE)
assert(t.staff_grant(staff, "control"), "control is a staff permission")
t.disconnect(staff)
staff = t.connect(STAFF_PROFILE)
assert(t.prepare(staff, { name = "Sweep Test", choices = { ranked = { "engineer" }, fallback = false } }))

local attacker = t.connect(ATTACKER_PROFILE)
assert(t.prepare(attacker, { name = "Sweep Attacker", choices = { ranked = { "assistant" }, fallback = false } }))
assert(t.ready(staff))
assert(t.ready(attacker))
t.preparation_steps(COUNTDOWN * t.tick_hz())
assert(t.round_status().phase == "playing", "the cohort is admitted")
assert(t.ui(staff, "observe") ~= nil, "staff with Control are offered the observer")

local prior_x, prior_y = t.pos(staff)
local prior_id = t.body_id(staff)
assert(t.seen(attacker, staff).kind == "player", "the attacker can see the original body")
-- Keep the viewer-scoped target token for the attack and the raw body id
-- for the later corpse census; `click` accepts the former, not the latter.
local prior_target = t.body_target(attacker, staff)

t.click(attacker, 2, 1, assert(t.target_at(attacker, 2, 1, "toolbox")))
t.run_ticks(2)
t.set_health(staff, { brute = 195 })
t.run_ticks(4)
assert(assert(t.body(staff)).animate, "195 brute leaves the prior body alive")

ui_controls.press(staff, "/action/0")
t.run_ticks(4)
assert(assert(t.body(staff)).plan == "observer", "staff now ride the observer")
local observer_id = t.body_id(staff)
assert(observer_id ~= prior_id, "the observer is a different body from the prior")

-- The captured target still names the body left behind after the Mind moves.
t.click(attacker, prior_x, prior_y, prior_target)
t.run_ticks(10)
t.run_seconds(3)
assert(
    body_animate_at(prior_id, prior_x, prior_y) == false,
    "the exact prior body remains in place as an inert corpse"
)

local dead_line = "the dead prior still routes"
t.messages(staff)
t.messages(attacker)
t.say(staff, dead_line)
t.run_ticks(2)
assert(received(staff, dead_line) == 1, "the dead-prior observer hears its routed line")
assert(received(attacker, dead_line) == 0, "a living attacker does not hear dead chat")
local routes = t.ledger_rows("LineRouted")
local route = routes[#routes]
assert(route and route.channel == "Dead", "the dead prior uses the declared channel")
assert(route.told == 1 and not route.spoke, "only the dead-prior observer is told")

-- Control remains granted: an active observer with a dead prior still owns
-- its seat until the player's real respawn releases that body.
t.run_seconds(3)
local observing = assert(t.body(staff))
assert(observing.plan == "observer" and observing.animate, "the observer stays active over a dead prior")
assert(body_animate_at(prior_id, prior_x, prior_y) == false, "the active observer leaves the corpse intact")
assert(t.body_id(staff) == observer_id, "the Mind still occupies the active observer")

-- A disconnected rider still occupies the body and prevents its sweep.
t.disconnect(staff)
t.run_seconds(3)
staff = t.connect(STAFF_PROFILE)
t.run_ticks(4)
assert(t.body_id(staff) == observer_id, "reconnect restores the active observer seat")
assert(
    assert(t.body(staff)).plan == "observer" and assert(t.body(staff)).animate,
    "the active observer stays seated after reconnect"
)
t.run_seconds(3)
assert(t.body_id(staff) == observer_id, "sweeps keep the occupied observer")
assert(assert(t.body(staff)).animate, "the occupied observer remains active")

-- Respawn follows the dead prior while the observer is still active and
-- granted; the next two sweep points remove only that empty observer.
t.respawn(staff)
t.ui_press(staff, "job/engineer")
t.run_ticks(4)
local fresh = assert(t.body(staff))
assert(fresh.plan == "human" and fresh.animate, "staff respawn into a living body")
local fresh_id = t.body_id(staff)
assert(fresh_id ~= observer_id and fresh_id ~= prior_id, "respawn releases the observer into a new body")
t.run_seconds(4)
assert(body_animate_at(prior_id, prior_x, prior_y) == false, "the sweep leaves the original corpse in place")
assert(#t.ledger_rows("ScriptEffectRefused") == 0, "no effect was refused")
assert(#t.script_errors() == 0, "no handler raised")
assert(t.destroy(observer_id) == "gone", "the empty observer was swept before the probe")
