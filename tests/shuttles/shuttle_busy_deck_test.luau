local bench = require("@helpers/shuttle_bench")

-- Nothing the people aboard are doing, and nothing lying or running on the
-- deck, holds a ship past its time.
local timings = t.content_module("shuttles/timings") :: any
type Direction = "north" | "south" | "east" | "west"

local function spawn(kind: string, prototype: string, x: number, y: number): number
    local made: any = t.staff_edit({ Spawn = { kind = kind, prototype = prototype, pos = { x = x, y = y, z = 0 } } })
    t.run_ticks(2)
    return assert(tonumber(made.entity), "the spawn names its entity")
end

local function step(player: number, direction: Direction, count: number): ()
    for _ = 1, count do
        t.move(player, direction)
        t.run_seconds(0.4)
    end
end

-- How long an empty liner takes to leave, called from the hall.
local caller = bench.world("b", 9, 13)
bench.use(caller, 8, 20, "berth_console")
local on_time = 0
while #t.ledger_rows("region_moved") == 0 and on_time < 20 * t.tick_hz() do
    t.run_ticks(1)
    on_time += 1
end
bench.clean()
-- `bench.use` has run two ticks before the count starts.
assert(on_time + 2 >= timings.IGNITION_SECONDS * t.tick_hz(), "the engines get their time")

-- The liner waits at the surface: its bow is at (7,21) and its panel at (6,24).
local driver = bench.world("b", 9, 13)
local climber = t.join()

-- A grenade goes off in the empty cabin, with everyone still in the hall.
local x, y = t.pos(driver)
local grenade = spawn("item", "frag_grenade", x, y)
t.click(driver, x, y, assert(t.target_at(driver, x, y, "frag_grenade")))
t.run_ticks(2)
t.use_self(driver)
t.tick()
t.drop(driver)
t.tick()
t.staff_edit({ Move = { target = grenade, pos = { x = 7, y = 29, z = 0 } } })
t.run_seconds(7)
local settled = t.ledger_rows("residue_settled") :: any
assert(#settled > 0, "the blast leaves dust")
for _, row in settled do
    assert(math.abs(row.at[1] - 7) <= 4 and row.at[2] >= 21 and row.at[2] < 34, "and all of it is on the deck")
end

-- Both walk aboard: the climber to the stern, the driver to the panel.
for _, player in { climber, driver } do
    local from = t.pos(player)
    step(player, if from > 7 then "west" else "east", math.abs(from - 7))
    for row = 20, 26 do
        if row == 20 or row == 21 then
            bench.use(player, 7, row, if row == 20 then "airlock" else "shuttle_hatch")
            t.run_seconds(0.75)
        end
        step(player, "south", 1)
    end
    step(player, if player == climber then "south" else "north", if player == climber then 3 else 2)
end
-- A router works its lamps in a loop for as long as it stands.
spawn("machine", "network_router", 5, 29)
local dragged = spawn("structure", "crate", 4, 26)
spawn("structure", "crate", 8, 29)
-- Somebody holds on to a patient.
local bearer, patient = t.join(), t.join()
bench.stand(bearer, 9, 26)
bench.stand(patient, 9, 27)
t.pull(bearer, 9, 27, t.body_target(bearer, patient))
t.run_seconds(3)

-- The driver sends the ship off and goes to fetch a crate. The climb takes two
-- seconds and the dragging a little over one, so both span the launch.
bench.use(driver, 6, 24, "flight_panel")
step(driver, "south", 2)
step(driver, "west", 2)
t.pull(driver, 4, 26, assert(t.target_at(driver, 4, 26, "crate")))
local hz = t.tick_hz()
local waited = 4 * 0.4 * hz
t.run_ticks(on_time - 1.5 * hz - waited)
waited = on_time - 1.5 * hz
t.drag(climber, 7, 29, t.body_target(climber, climber), 8, 29, assert(t.target_at(climber, 8, 29, "crate")))
local last_step = 0
while #t.ledger_rows("region_moved") == 0 and waited < on_time + 5 * hz do
    if waited >= on_time - 0.5 * hz and waited - last_step >= 0.2 * hz then
        t.move(driver, "east")
        last_step = waited
    end
    t.run_ticks(1)
    waited += 1
end
bench.clean()
assert(waited == on_time, string.format("the ship leaves %d ticks late", waited - on_time))
assert(#t.ledger_rows("residue_cleared") == 0 and #t.ledger_rows("residue_swept") == 0, "the dust is still there")

-- They are on the ship's own map now. Both go on with what they were at.
local x_launch, y_launch = t.pos(driver)
local start_x, drag_y = bench.aloft(5, 26)
assert(x_launch > start_x and y_launch == drag_y and waited - last_step < 0.2 * hz, "the driver is in the middle of a step")
local function pulls(player: number): number?
    local pulling: any = t.inspect(t.body_id(player), "Pulling")
    return if pulling then pulling.target else nil
end
assert(pulls(driver) == dragged, "and still has the crate")
assert(#t.ledger_rows("DoAfterStarted") == 1)
local climb_x, climb_y = t.pos(climber)
local ladder_x, ladder_y = bench.aloft(7, 29)
assert(climb_x == ladder_x and climb_y == ladder_y, "the climber is not up yet")
t.run_seconds(1)
climb_x, climb_y = t.pos(climber)
assert(climb_x == ladder_x + 1 and climb_y == ladder_y, "the climb ends on the crate, in the air")
-- The jolt has floored all four by now. Nobody has let go.
assert(#t.ledger_rows("posture_held") == 4, `{#t.ledger_rows("posture_held")} fell`)
assert(pulls(driver) == dragged, "the crate is still in hand after the fall")
assert(pulls(bearer) == t.body_id(patient), "and so is the patient")
assert(#t.ledger_rows("DoAfterInterrupted") == 0 and #t.script_errors() == 0)
