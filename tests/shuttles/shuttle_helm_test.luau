local bench = require("@helpers/shuttle_bench")
local ui_controls = require("@helpers/ui_controls")
local timings = t.content_module("shuttles/timings") :: any
local helm = t.content_module("shuttles/helm") :: any

-- Steering a ship from its cabin panel. The ground map is 15 tiles by 50 and the
-- liner 9 by 13, so there is room to fly north and south and little to the side.
type Pose = { x: number, y: number, height: number }

local function rows(event: string): { any }
    return t.ledger_rows(event) :: any
end

local function moves(): number
    return #rows("region_moved")
end

local function until_moved(count: number, limit_seconds: number): ()
    for _ = 1, limit_seconds * t.tick_hz() do
        if moves() == count then
            return
        end
        t.run_ticks(1)
    end
    assert(false, `{moves()} moves after {limit_seconds} s, not {count}`)
end

local function heard(player: number, words: string): ()
    local said = table.concat(t.messages(player), " ")
    assert(string.find(said, words, 1, true), `{words}: {said}`)
end

-- Until the wind of a landing blows, on top of that of the takeoff.
local function until_blown(): ()
    for _ = 1, 60 * t.tick_hz() do
        if #rows("wind_source_started") == 2 then
            return
        end
        t.run_ticks(1)
    end
    error("no landing blast")
end

-- Where an order last ended.
local function ended(): Pose
    local all = rows("chart_drive_ended")
    return all[#all].at.pose
end

-- A liner in the air with a pilot at its panel and a rider behind the pilot, and
-- somebody in the hall.
local function aloft(): (number, number, SpecObservedTarget, number)
    local caller = bench.world("b", 9, 13)
    local pilot, rider = t.join(), t.join()
    bench.stand(pilot, 7, 25)
    bench.stand(rider, 7, 26)
    bench.use(caller, 8, 20, "berth_console")
    until_moved(1, 8)
    t.run_seconds(2)
    local x, y = t.pos(pilot)
    local panel = assert(t.target_at(pilot, x - 1, y - 1, "flight_panel"))
    t.messages(pilot)
    t.click(pilot, x - 1, y - 1, panel)
    t.run_ticks(2)
    heard(pilot, "You have the helm")
    -- The way it had on from the takeoff is lost first.
    t.run_seconds(4)
    return caller, pilot, panel, rider
end

-- A held direction glides the ship. It gains speed, keeps it, and keeps some way
-- on when the key is let go. The order book stays short however long it is held.
local caller, pilot, _, rider = aloft()
local console = assert(t.target_at(caller, 8, 20, "berth_console"))
-- High over every roof there is room to fly.
ui_controls.press(pilot, "/act/climb")
t.run_seconds(12)
assert(math.abs(ended().height - 6) < 0.05, `it stops at the top, not at {ended().height}`)
t.hold_direction(pilot, "south")
t.run_seconds(1.5)
t.hold_direction(pilot)
t.run_seconds(5)
local start = ended()
local orders = #rows("chart_drive_started")
t.hold_direction(pilot, "north")
t.run_seconds(4)
assert(#rows("chart_drive_started") - orders <= 8, `{#rows("chart_drive_started") - orders} orders in four seconds`)
t.hold_direction(pilot)
t.run_seconds(0.5)
local let_go = ended()
t.run_seconds(4)
local rest = ended()
assert(start.y - let_go.y > 15, `four seconds took it {start.y - let_go.y} tiles`)
assert(let_go.y - rest.y > 2, `it keeps some way on, not {let_go.y - rest.y} tiles`)
assert(math.abs(rest.x - start.x) < 0.01, "and holds its line")
local before = #rows("chart_drive_started")
t.run_seconds(2)
assert(#rows("chart_drive_started") == before, "at rest it orders nothing")
local px, py = t.pos(pilot)
assert(px == 14 and py == 14, `the pilot has not moved from the panel, {px},{py}`)

-- The map ends to the west. The ship stops with its whole outline over it.
t.hold_direction(pilot, "west")
t.run_seconds(5)
t.hold_direction(pilot)
t.run_seconds(1)
local edge = ended()
t.hold_direction(pilot, "east")
t.run_seconds(5)
t.hold_direction(pilot)
t.run_seconds(1)
assert(math.abs((ended().x - edge.x) - (15 - 9)) < 0.05, `six tiles from edge to edge, not {ended().x - edge.x}`)
local told = table.concat(assert(t.examine(caller, 8, 20, console)).lines, " ")
assert(string.find(told, "steering the ship by hand", 1, true) and string.find(told, "edge of the charted ground", 1, true), told)

-- Down on the roof of the hall it stops, and says why. Over open ground it goes
-- on down, and never sits on it.
t.messages(pilot)
ui_controls.press(pilot, "/act/descend")
t.run_seconds(10)
heard(pilot, "There is a roof below")
ui_controls.press(pilot, "/act/climb")
t.run_seconds(4)
t.hold_direction(pilot, "south")
t.run_seconds(5)
t.hold_direction(pilot)
ui_controls.press(pilot, "/act/descend")
t.run_seconds(12)
assert(math.abs(ended().height - 1) < 0.05, `it stops a level up, not at {ended().height}`)
ui_controls.press(pilot, "/act/climb")
t.run_seconds(3)
ui_controls.press(pilot, "/act/stop")
t.run_seconds(2)
assert(ended().height > 2 and ended().height < 5, `{ended().height}`)

-- While it is steered nothing comes down. Being dragged away takes the hands off, and
-- after a while the ship flies on to its berth with the whole warning.
assert(moves() == 1 and #rows("lunatic/tfs:landing_warned") == 0)
local function part(how: string, words: string, act: () -> ()): ()
    t.messages(pilot)
    act()
    t.run_seconds(0.5)
    heard(pilot, words)
    assert(#rows("direction_released") > 0, how)
end
part("leaving", "moved away", function()
    t.pull(rider, px, py, t.body_target(rider, pilot))
    t.run_ticks(2)
    t.move(rider, "south")
end)
-- The outside picture is gone with the helm. On its way home the ship leaps to the
-- timetable's course at a height where nobody aboard may see the ground.
t.received(pilot)
local quiet = moves()
t.run_seconds(helm.IDLE_SECONDS - 2)
assert(moves() == quiet and #rows("lunatic/tfs:landing_warned") == 0, "it hangs for a while")
until_moved(2, 5 + timings.TAKEOFF_SECONDS + timings.LANDING_SECONDS)
for _, frame in t.received(pilot) :: any do
    assert(frame.kind ~= "Camera", "no picture on the way home")
end
assert(#rows("session_camera_closed") == 1 and #rows("session_camera_refused") == 0, "and nobody asks for it again")
local landing = rows("region_moved")[2]
assert(landing.target_site == "terminal_b")
assert(landing.tick - rows("lunatic/tfs:landing_warned")[1].tick == timings.LANDING_WARNING_SECONDS * t.tick_hz())
bench.clean()

-- Nobody steers without power, on the floor, gone from the round or with the
-- outside picture closed. Each time the hands come off and the ship comes home.
for _, case in { "power", "down", "gone", "closed" } do
    local _, hand, board = aloft()
    t.hold_direction(hand, "south")
    t.run_seconds(2)
    if case == "power" then
        local x, y = t.pos(hand)
        assert(t.destroy(assert(t.target_at(hand, x - 2, y - 1, "generator"))) == nil)
        t.run_seconds(2)
        heard(hand, "no power")
        t.messages(hand)
        t.click(hand, x - 1, y - 1, board)
        t.run_seconds(0.5)
        heard(hand, "no power")
    elseif case == "down" then
        t.set_health(hand, { brute = 150 })
        t.run_seconds(2)
        heard(hand, "lose hold of the helm")
    elseif case == "gone" then
        t.disconnect(hand)
    else
        t.ui_close(hand, "helm")
        t.run_seconds(1)
        heard(hand, "outside picture")
    end
    t.run_seconds(4)
    local still = #rows("chart_drive_started")
    t.run_seconds(2)
    assert(#rows("chart_drive_started") == still, case .. ": it comes to rest")
    until_moved(2, helm.IDLE_SECONDS + timings.TAKEOFF_SECONDS + timings.LANDING_SECONDS + 2)
    bench.clean()
end

-- The trip outlives the panel, too.
local _, lonely, wreck = aloft()
assert(t.destroy(wreck) == nil)
t.run_seconds(1)
assert(t.body(lonely))
until_moved(2, 6 + timings.TAKEOFF_SECONDS + timings.LANDING_SECONDS)
bench.clean()

-- The timetable takes the ship past the edge of the map. There is nothing to see
-- out there, so nobody gets the helm until all of it is back over the ground. What
-- blows at the pad stops with the hands on, and only then.
local ordered = bench.world("b", 9, 13)
local waits = t.join()
bench.stand(waits, 7, 25)
bench.use(ordered, 8, 20, "berth_console")
until_moved(1, 8)
t.run_seconds(4.5)
local at_x, at_y = t.pos(waits)
local board = assert(t.target_at(waits, at_x - 1, at_y - 1, "flight_panel"))
local function ask(words: string): ()
    t.messages(waits)
    t.click(waits, at_x - 1, at_y - 1, board)
    t.run_ticks(2)
    heard(waits, words)
end
ask("beyond the charted ground")
assert(#rows("session_camera_opened") == 0, "no picture of nothing")
t.run_seconds(timings.TAKEOFF_SECONDS - 4.5 + 2.5)
ask("You have the helm")
assert(#rows("session_camera_opened") == 1)
t.ui_close(waits, "helm")
until_blown()
ask("You have the helm")
t.run_ticks(2)
assert(#rows("wind_source_ended") == #rows("wind_source_started"), "the blast is over")
for _, row in rows("script_effect_refused") do
    assert(row.effect ~= "wind.stop", "nothing is stopped that does not blow")
end
