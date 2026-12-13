local bench = require("@helpers/access_bench")
local clock = require("@helpers/clock")

local function leaf(): SpecDoorState
    return assert(t.door_on_face(5, 1, "west"))
end

-- Knocking a rider from a crate sends their body across the edge. Launch
-- 450 ms ahead for a blocked start, or 250 ms ahead for a late obstruction.
local function obstruct(late: boolean): ()
    bench.world("straddle", bench.spawn("assistant", 3) .. ", " .. bench.spawn("engineer", 5)
        .. ', (4, 1, "crate"), (5, 1, "windoor", { "dir": "west", "access": "station.engineering" })', "")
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
    t.run_ticks(due - t.now() - clock.deadline_ticks(if late then 0.25 else 0.45))
    t.click(helper, 4, 1, assert(t.target_at(helper, 4, 1, "crate")))
    t.run_ticks(due - t.now())
    assert(leaf().open and leaf().moving == late, "only the late case starts to close")
    if late then
        t.run_ticks(clock.deadline_ticks(0.2))
    end
    assert(leaf().open and not leaf().moving, "obstruction leaves the edge passable")
    local refused = t.ledger_rows("DoorOperation")
    assert(#refused == 1 and refused[1].success == false, "one reply for the blocked close")
    t.tick()
    assert(#t.ledger_rows("DoorOperation") == 2, "the overdue close retries on the very next tick")
    t.run_seconds(2)
    local rows = t.ledger_rows("DoorOperation")
    for index, row in rows do
        assert(row.forced == false and row.success == (index == #rows), "one ordinary close succeeds")
    end
    assert(t.pos(rider) > 4, "the rider clears the edge")
    assert(not leaf().open and not leaf().moving, "the door finally closes")
    assert(#t.script_errors() == 0)
end

obstruct(false)
obstruct(true)
