-- Exercise the shipped placement, including the host cable crossing at (8, 8).
local belt_bench = require("@helpers/belt_bench")
local clock = require("@helpers/clock")
local composition = require("@helpers/composition")
local power = require("@helpers/power")

t.world_file("cargo_box.ron", 7, "free_build")
local player = t.join()
t.tick()
power.pass()

assert(composition.matches(5, 7, { "station_base", "titanium_blue" }), "blue cargo deck")
assert(composition.matches(3, 11, { "station_base", "titanium_wall" }), "inner hull")
assert(composition.bare(2, 13, "space") and composition.bare(8, 13, "space"), "aft cutouts")
assert(assert(t.structure_at(3, 13)).id == "shuttle_burst_left", "port burst engine")
assert(assert(t.structure_at(7, 13)).id == "shuttle_burst_right", "starboard burst engine")
assert(assert(t.light_at(3, 4)).lit and assert(t.light_at(7, 10)).lit, "both wall lights")
assert(assert(t.light_at(11, 7)).lit, "dock light")
for _, y in { 5, 6, 8, 9 } do
    local door = assert(t.door_at(8, y))
    assert(door.powered and not door.open, "closed and powered at row " .. y)
end

t.move(player, "west")
t.run_ticks(clock.deadline_ticks(0.6) + 2)
assert(not assert(t.door_at(8, 8)).open, "the dock airlock requires supply access")
t.click(player, 10, 8, assert(t.target_at(player, 10, 8, "id_assistant")))
t.run_ticks(2)
t.move(player, "west")
t.run_ticks(clock.deadline_ticks(0.6) + 2)
assert(assert(t.door_at(8, 8)).open, "board through the dock airlock")
for _ = 1, 2 do
    t.move(player, "west")
    t.run_ticks(clock.deadline_ticks(0.2) + 1)
end
local x, y = t.pos(player)
assert(x == 7 and y == 8, "crossed the region boundary at " .. x .. "," .. y)
t.swap_hands(player)
t.run_ticks(2)

local function press(offset: number): ()
    t.click(player, 7, 7, assert(t.target_at(player, 7, 7, "loading_buttons")), 25, offset)
    t.run_ticks(clock.deadline_ticks(1.1) + 2)
end

t.swap_hands(player)
t.drop(player)
t.run_ticks(2)
press(8)
assert(not assert(t.door_at(8, 5)).open, "the loading button keeps station supply access")
t.click(player, 7, 8, assert(t.target_at(player, 7, 8, "id_assistant")))
t.run_ticks(2)
t.swap_hands(player)

press(8)
assert(assert(t.door_at(8, 5)).open and not assert(t.door_at(8, 9)).open, "upper switch")
t.run_seconds(3.1)
assert(assert(t.door_at(8, 5)).open, "the blast door holds open until switched")
-- Belts lie under the doors. Out here nothing has weight, so nobody rides one.
local function lies_under_the_door(y: number): ()
    assert(t.target_at(player, 8, y, "conveyor_belt"), "a belt lies under the open door")
    belt_bench.put(player, 8, y)
    t.run_seconds(0.6)
    belt_bench.at(player, 8, y, "a belt without gravity carries nobody")
    belt_bench.put(player, 7, 8)
end
lies_under_the_door(5)
press(-8)
press(8)
assert(not assert(t.door_at(8, 5)).open and assert(t.door_at(8, 9)).open, "lower switch")
lies_under_the_door(9)
press(-8)
assert(not assert(t.door_at(8, 9)).open, "closed both loading doors")
assert(assert(t.room_pressure(5, 7)) > 90, "the cabin holds air beside the engine bay")
