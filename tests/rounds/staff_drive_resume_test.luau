-- A player who reconnects while staff drive their body waits for it
-- (`content/lib/crew/mind_resume.luau`): the refusal can clear, so no
-- fresh Mind or body is made, and the player resumes their own body once
-- staff release it.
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
local attached = #t.ledger_rows("mind_attached")

t.disconnect(owner)
t.run_ticks(4)
local returned = t.connect(OWNER)
t.run_seconds(3)
-- Forced red: treating `staff_drive` as permanent starts the player over here.
assert(not pcall(t.body_id, returned), "the reconnect waits bodyless while staff drive the body")
assert(#t.ledger_rows("mind_attached") == attached, "and no Mind is attached meanwhile")

assert(t.staff_release(staff), "staff let the body go")
t.run_seconds(3)
assert(t.body_id(returned) == body, "the player resumes their own body after the release")
