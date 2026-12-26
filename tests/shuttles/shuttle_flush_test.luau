-- A pilot sets a ship down wall to wall with a room, cuts through both walls
-- from inside and walks in, with a player's tools and no door. Then the ship leaves
-- with one person in each half of the hole.
local bench = require("@helpers/shuttle_bench")
local spot = require("@helpers/shuttle_spot")

-- The liner's east wall, and the room's west wall right beside it.
local HULL, WALL, ROW = 11, 12, spot.Y + 9
local PANEL_X, PANEL_Y = 6, spot.Y + 3

local _, ada = spot.aloft({ room_beside = ROW - 2, ground = '(16,44,"floodlight"),' })
spot.fly_to(ada, spot.Y, 0.45)
local bo = t.join()

local function moves(): number
    return #t.ledger_rows("region_moved")
end

local function until_moved(count: number, limit_seconds: number): ()
    for _ = 1, limit_seconds * t.tick_hz() do
        if moves() == count then
            break
        end
        t.run_ticks(1)
    end
    bench.clean()
    assert(moves() == count, `{moves()} moves, not {count}`)
end

-- Her own "Set down", on the open ground right beside the room.
local function set_down(): ()
    spot.land(ada)
    until_moved(2, 20)
    t.run_seconds(5)
end

local function walk(player: number, x: number, y: number): ()
    for _ = 1, 20 do
        local at_x, at_y = t.pos(player)
        if at_x == x and at_y == y then
            return
        end
        t.move(player, if at_x < x then "east" elseif at_x > x then "west" elseif at_y < y then "south" else "north")
        t.run_ticks(5)
    end
    local at_x, at_y = t.pos(player)
    error(`stuck at {at_x},{at_y} on the way to {x},{y}: {table.concat(t.messages(player), " ")}`)
end

local function heard(player: number, words: string): ()
    local said = table.concat(t.messages(player), " ")
    assert(string.find(said, words, 1, true), `{words}: {said}`)
end

local function panel_says(player: number): string
    local panel = assert(t.target_at(player, PANEL_X, PANEL_Y, "flight_panel"), "the panel is in reach")
    return table.concat(assert(t.examine(player, PANEL_X, PANEL_Y, panel)).lines, " ")
end

-- Whether a person is drawn for `player` on a tile of the row both walls stand in.
local function sees(player: number, x: number): boolean
    return #t.drawn_at(player, x, ROW) > 0
end

local function pressures(): (number, number)
    return assert(t.room_pressure(9, ROW - 1, 0)), assert(t.room_pressure(14, ROW, 0))
end

-- Ten seconds for the plating, four for the girder behind it.
local function cut_through(player: number, x: number, component: string): ()
    t.click_component(player, x, ROW, assert(t.component_instance(x, ROW, component), component))
    t.run_seconds(10.5)
    local girder = assert(t.target_at(player, x, ROW, "girder"), "a girder is left standing")
    t.click(player, x, ROW, girder)
    t.run_seconds(4.5)
    assert(not t.target_at(player, x, ROW, "girder"), "the girder is gone")
end

bench.stand(bo, 13, ROW)
set_down()
local cabin, room = pressures()
assert(cabin > 95 and room < 55, `two airs behind two walls, {cabin} and {room}`)

-- Both walls come down from inside the cabin. Neither air is lost to the world
-- outside, which is thicker than either.
assert(not string.find(panel_says(ada), "The hull is open", 1, true), panel_says(ada))
walk(ada, 8, ROW - 1)
walk(ada, 10, ROW - 1)
walk(ada, 10, ROW)
assert(not sees(ada, 13) and not sees(bo, 10), "nobody sees through the walls")
t.give(ada, "welder")
t.run_ticks(2)
t.use_self(ada)
t.run_ticks(2)
cut_through(ada, HULL, "titanium_wall")
assert(table.find(t.items_at(HULL, ROW, 0), "titanium"), "the hull's plating can be used again")
walk(ada, HULL, ROW)
cut_through(ada, WALL, "wall")
heard(bo, "The rushing air drags you")
t.run_seconds(20)
cabin, room = pressures()
assert(math.abs(cabin - room) < 4 and cabin > 75 and cabin < 101, `one air on both sides, {cabin} and {room}`)

-- They meet at the hole. A wrench goes across, and a bottle flies through.
walk(bo, 13, ROW)
t.messages(bo)
t.say(ada, "Anybody home?")
t.run_ticks(4)
heard(bo, "Anybody home?")
assert(sees(ada, 13) and sees(bo, HULL), "they see each other through the hole")
t.drop(ada)
t.give(bo, "wrench")
walk(bo, WALL, ROW)
t.drop(bo)
walk(bo, 13, ROW)
local wrench = assert(t.target_at(ada, WALL, ROW, "wrench"), "the wrench lies in reach")
t.click(ada, WALL, ROW, wrench)
t.run_ticks(3)
assert(t.hands(ada).held == "wrench", "and is in her hand")
walk(ada, 9, ROW)
t.give(bo, "water_bottle")
t.throw(bo, 8, ROW - 1)
t.run_seconds(1)
local flown = false
for x = 7, 10 do
    for y = ROW - 2, ROW + 1 do
        flown = flown or table.find(t.items_at(x, y, 0), "water_bottle") ~= nil
    end
end
assert(flown, "the bottle lands in the cabin")
walk(bo, 13, ROW + 1)
walk(ada, 14, ROW)

-- He sends the ship off from its panel, and both are back in the hole in time: one
-- in each half. Nobody is halved, and nobody changes sides.
walk(ada, 14, ROW - 1)
walk(bo, 13, ROW)
walk(bo, 10, ROW)
walk(bo, 10, ROW - 1)
walk(bo, 7, ROW - 1)
walk(bo, 7, PANEL_Y + 1)
walk(ada, 13, ROW - 1)
walk(ada, 13, ROW)
walk(ada, WALL, ROW)
assert(string.find(panel_says(bo), "The hull is open", 1, true), panel_says(bo))
t.messages(ada)
t.messages(bo)
bench.use(bo, PANEL_X, PANEL_Y, "flight_panel")
heard(bo, "The hull is open")
walk(bo, 7, ROW - 1)
walk(bo, 10, ROW - 1)
walk(bo, 10, ROW)
walk(bo, HULL, ROW)
heard(ada, "The ship beside you leaves in 5 s with a hole in its hull")
local sealed = assert(t.room_gas(14, ROW, 0))
local sealed_k = assert(t.room_temperature(14, ROW, 0))
assert((sealed.hcn or 0) == 0 and (sealed.methane or 0) == 0, "no outside air through the joined hulls")
until_moved(3, 10)
local at_x, at_y = t.pos(ada)
assert(at_x == WALL and at_y == ROW, `she stays in the room's wall, not at {at_x},{at_y}`)
local sky_x, sky_y = bench.aloft(HULL, ROW - spot.Y + 21)
at_x, at_y = t.pos(bo)
assert(at_x == sky_x and at_y == sky_y, `he flies in the ship's, not at {at_x},{at_y}`)
-- The air of this world is thicker than theirs, so it comes in at both halves and
-- pushes them inward.
t.run_seconds(8)
heard(ada, "The rushing air drags you")
heard(bo, "The rushing air drags you")
local exposed = assert(t.room_gas(14, ROW, 0))
local exposed_k = assert(t.room_temperature(14, ROW, 0))
local exposed_kpa = assert(t.room_pressure(14, ROW, 0))
assert(exposed_kpa > 110, `the room lies open to the world at {exposed_kpa} kPa`)
assert(exposed_k < sealed_k, `the incoming air cools the room from {sealed_k} to {exposed_k} K`)
assert((exposed.hcn or 0) > 0 and (exposed.methane or 0) > 0, "HCN and methane reach the room together")
at_x, at_y = t.pos(ada)
assert(at_x > WALL and at_x < 17, `she is still in the room, not at {at_x},{at_y}`)
for _, player in { ada, bo } do
    -- A breath of this world's air on the way costs up to 40, or nothing.
    assert(t.health(player).health >= 57, `{player} is well: {t.health(player).health}`)
end
until_moved(4, 60)
t.run_seconds(1)
at_x, at_y = t.pos(bo)
assert(at_x > 3 and at_x < HULL and at_y > 6 and at_y < 18, `he comes down in the cabin, not at {at_x},{at_y}`)
assert(#t.ledger_rows("lunatic/tfs:overboard") == 0, "nobody was blown out")
