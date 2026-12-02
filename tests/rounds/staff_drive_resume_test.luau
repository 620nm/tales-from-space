-- A player who reconnects while staff drive their body resumes it at once
-- (engine docs/control/seat.md): the Welcome hands them the body, staff
-- keep control of it, and the player's own input moves it again once staff
-- release it.
local access_bench = require("@helpers/access_bench")

local COUNTDOWN = 120
local OWNER = string.format("%064x", 9701)
local STAFF = string.format("%064x", 9702)

t.world(
    access_bench.source("staff drive resume", access_bench.spawn("assistant", 2), ""),
    7,
    "space_station"
)
local owner = t.connect(OWNER)
assert(t.prepare(owner, {
    name = "Resume Tester",
    choices = { ranked = { "assistant" }, fallback = false },
}))
assert(t.ready(owner))
local staff = t.connect(STAFF)
t.preparation_steps(COUNTDOWN * t.tick_hz())
assert(t.round_status().phase == "playing", "the owner is admitted")
local body = t.body_id(owner)
assert(t.staff_drive(staff, owner), "staff take the owner's body")
t.run_ticks(2)

t.disconnect(owner)
t.run_ticks(4)
local returned = t.connect(OWNER)
t.run_ticks(4)
-- Forced red: refusing the owner's own Mind during a drive leaves them bodyless.
assert(t.body_id(returned) == body, "the reconnect resumes the driven body")
local held_x = t.pos(returned)
t.move(returned, "east")
t.run_seconds(1)
assert(t.pos(returned) == held_x, "staff hold control of the body")

assert(t.staff_release(staff), "staff let the body go")
t.run_ticks(2)
t.move(returned, "east")
t.run_seconds(1)
assert(t.pos(returned) ~= held_x, "the player's own input moves the body again")
