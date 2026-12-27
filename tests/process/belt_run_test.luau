-- A conveyor belt as whoever rides, powers and builds it knows it.
local bench = require("@helpers/belt_bench")

local END_X, END_Y = bench.END_X, bench.END_Y

local function rides_to_the_end(player: number, x: number, y: number, why: string): ()
    local at_x, at_y = bench.ride(player, x, y)
    assert(at_x == END_X and at_y == END_Y, `{why}: left at {at_x},{at_y}`)
end

local function stays(player: number, x: number, y: number, why: string): ()
    local at_x, at_y = bench.ride(player, x, y)
    assert(at_x == x and at_y == y, `{why}: carried to {at_x},{at_y}`)
end

local function belt_sprite(x: number, y: number): string?
    local tile = t.structure_at(x, y)
    return if tile ~= nil and tile.id == "conveyor_belt" then tile.sprite else nil
end

-- ---------------------------------------------------------------
-- 1. One outlet at the far end runs all ten tiles, corner included, with no
--    control on the belt; a person and a loose thing ride it to its end.
-- ---------------------------------------------------------------
local p = bench.world({ items = '(2, 2, "wrench")' })
assert(belt_sprite(9, 2) == "belt_forward_w_s", `the corner bends by itself: {belt_sprite(9, 2)}`)
t.run_seconds(bench.RIDE_SECONDS)
assert(t.item_at(END_X, END_Y, "wrench") ~= nil, "the wrench rode the whole belt from the start")
rides_to_the_end(p, 2, 2, "a person rides as the wrench did")

-- ---------------------------------------------------------------
-- 2. A cut stops it and power alone starts it again.
-- ---------------------------------------------------------------
bench.cut_power()
stays(p, 3, 2, "a dark belt carries nobody")
bench.restore_power()
t.run_seconds(bench.RIDE_SECONDS)
bench.at(p, END_X, END_Y, "the belt starts as soon as it has power")

-- ---------------------------------------------------------------
-- 3. Prying a middle tile leaves two runs: the one with the outlet still
--    runs, the other is dark. The pried length laid back joins them again.
-- ---------------------------------------------------------------
bench.put(p, 5, 3)
t.give(p, "crowbar")
bench.click(p, 5, 2, "conveyor_belt")
t.run_seconds(4.5)
assert(t.structure_at(5, 2) == nil and t.count_items("belt_stack") == 1, "a length comes up")
rides_to_the_end(p, 6, 2, "the part with the outlet runs on")
stays(p, 3, 2, "the part without one is dark")

bench.put(p, 4, 3)
t.drop(p)
t.run_ticks(2)
bench.click(p, 5, 2, "belt_stack")
assert(t.hands(p).held == "belt_stack", "the length is in hand")
bench.click(p, 4, 2, "conveyor_belt")
assert(belt_sprite(5, 2) ~= nil, "used on a belt, the next length goes where that belt points")
assert(t.count_items("belt_stack") == 0, "and is spent")
t.run_seconds(2.5)
rides_to_the_end(p, 3, 2, "the run is whole again")

-- ---------------------------------------------------------------
-- 4. A length laid on the deck runs toward the builder, and a wrench turns it
--    a quarter: clockwise, and back on the right click.
-- ---------------------------------------------------------------
bench.put(p, 3, 4)
t.give(p, "belt_stack")
t.click_tile(p, 3, 5)
t.run_ticks(2)
assert(belt_sprite(3, 5) == "belt_stopped_s_n", `it runs toward the builder: {belt_sprite(3, 5)}`)
t.drop(p)
t.run_ticks(2)
t.give(p, "wrench")
bench.click(p, 3, 5, "conveyor_belt")
assert(belt_sprite(3, 5) == "belt_stopped_w_e", `clockwise: {belt_sprite(3, 5)}`)
bench.click(p, 3, 5, "conveyor_belt", "secondary")
assert(belt_sprite(3, 5) == "belt_stopped_s_n", `and back: {belt_sprite(3, 5)}`)
assert(#t.script_errors() == 0, "belts run without script errors")

-- ---------------------------------------------------------------
-- 5. Somebody buckled in stays put until they let themselves out.
-- ---------------------------------------------------------------
p = bench.world({ structures = '                (5, 2, "shuttle_seat"),\n' })
bench.put(p, 5, 1)
local seat = assert(t.target_at(p, 5, 2, "shuttle_seat"), "the seat is in view")
t.drag(p, 5, 1, t.body_target(p, p), 5, 2, seat)
t.run_seconds(bench.RIDE_SECONDS)
bench.at(p, 5, 2, "a buckled person does not ride")
bench.click(p, 5, 2, "shuttle_seat")
t.run_seconds(bench.RIDE_SECONDS)
bench.at(p, END_X, END_Y, "freed, they ride like anybody")

-- Nor does a seat that is torn out from under them hold them for good.
bench.put(p, 5, 1)
seat = assert(t.target_at(p, 5, 2, "shuttle_seat"), "the seat is in view")
t.drag(p, 5, 1, t.body_target(p, p), 5, 2, seat)
t.run_seconds(1)
bench.at(p, 5, 2, "buckled in again")
assert(t.destroy(seat) == nil, "the seat is torn out")
t.run_seconds(1.5 + bench.RIDE_SECONDS)
bench.at(p, END_X, END_Y, "with no seat left, they ride again")
assert(#t.script_errors() == 0, "seats tell the belt without script errors")

-- ---------------------------------------------------------------
-- 6. No gravity, no ride.
-- ---------------------------------------------------------------
p = bench.world({ gravity = 0 })
stays(p, 3, 2, "nothing presses a weightless body to the belt")
