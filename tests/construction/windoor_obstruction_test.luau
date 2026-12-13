local bench = require("@helpers/access_bench")
local clock = require("@helpers/clock")

local function leaf(): SpecDoorState
    return assert(t.door_on_face(5, 1, "west"))
end

-- A straight push crosses the edge as the motor starts. In zero gravity
-- a glancing bounce off the north wall keeps the rider in the edge for
-- three attempts before they drift clear.
local function obstruct(late: boolean): ()
    local spawn = if late then bench.spawn("assistant", 3) else '(3, 2, "player_spawn", { "jobs": "assistant" })'
    local map = bench.source("straddle", spawn .. ", " .. bench.spawn("engineer", 5)
        .. ', (4, 1, "crate"), (5, 1, "windoor", { "dir": "west", "access": "station.engineering" })', "")
    if not late then
        map = map:gsub("legend:", "environment: (kind: Exact(space), gravity_m_s2: Exact(0.0)), legend:")
    end
    t.world(map, 0)
    local helper = t.join("assistant")
    local rider = t.join("engineer")
    t.run_seconds(1)
    t.move(rider, "west")
    t.tick()
    local due = t.now() + clock.deadline_ticks(0.9) + clock.deadline_ticks(5)
    t.run_seconds(1)
    assert(leaf().open, "bump opens the door")
    t.drag(rider, 5, 1, t.body_target(rider, rider), 4, 1, assert(t.target_at(rider, 4, 1, "crate")))
    t.run_seconds(2.2)
    assert(t.pos(rider) == 4, "rider climbs the crate")
    t.run_ticks(due - t.now() - clock.deadline_ticks(if late then 0.25 else 0.75))
    if not late then
        t.set_health(rider, { oxy = 75 }) -- keeps the rider from bracing
    end
    t.click(helper, 4, 1, assert(t.target_at(helper, 4, 1, "crate")))
    t.run_ticks(due - t.now())
    assert(leaf().open and leaf().moving == late, "only the late case starts to close")
    if late then
        t.run_ticks(clock.deadline_ticks(0.2))
    end
    local refusals = if late then 1 else 3
    for attempt = 1, refusals do
        local rows = t.ledger_rows("DoorOperation")
        assert(#rows == attempt and rows[attempt].success == false, "one reply for each blocked close")
        assert(leaf().open and not leaf().moving, "obstruction leaves the edge passable")
        t.run_ticks(clock.deadline_ticks(1) - 1)
        assert(#t.ledger_rows("DoorOperation") == attempt and not leaf().moving, "no early retry")
        t.tick()
    end
    assert(leaf().moving, "the motor retries within a second of clearance")
    t.run_seconds(1)
    local rows = t.ledger_rows("DoorOperation")
    assert(#rows == refusals + 1, "one final close after clearance")
    for index, row in rows do
        assert(row.forced == false and row.success == (index == #rows), "one ordinary close succeeds")
    end
    assert(t.pos(rider) > 4, "the rider clears the edge")
    assert(not leaf().open and not leaf().moving, "the door finally closes")
    assert(#t.script_errors() == 0)
end

obstruct(false)
obstruct(true)
